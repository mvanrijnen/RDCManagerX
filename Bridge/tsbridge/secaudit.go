package main

// Security check of a tailnet as far as this node can see it (issue #47). It reports facts only; RDCManagerX judges
// them (RdcmX.TailnetAudit) and says that this finds known mistakes, not that a tailnet is safe.
//
//   - The packet filter rules the control server sends to this node: who may connect TO this node. RDCManagerX needs
//     no inbound connections at all; a rule from every device on every port means the tailnet very likely still
//     has the default allow-all policy.
//   - This node's tags, the tailnet lock state, shared-in devices, offered exit nodes and subnet routers.
//   - Optional port probes from this node to the user's own targets (resolved like a forward: tailnet only), to see
//     whether the ACL lets this node reach more than RDP.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"tailscale.com/tailcfg"
)

// securityRequest is the JSON TsNetSecurityCheck gets.
type securityRequest struct {
	Targets []string `json:"targets"` // host names or Tailscale IPs, resolved in the tailnet only
	Ports   []int    `json:"ports"`   // ports to probe on every target; empty = no probes
}

// inboundRule: one packet filter rule that lets other devices connect to this node.
type inboundRule struct {
	Src       []string `json:"src"`
	Ports     []string `json:"ports"`
	AnySource bool     `json:"anySource"` // every device of the tailnet (or the internet range) may connect
	AllPorts  bool     `json:"allPorts"`  // on every port
}

type subnetRouter struct {
	Name   string   `json:"name"`
	Routes []string `json:"routes"`
}

type probeResult struct {
	Target string `json:"target"`
	Name   string `json:"name,omitempty"` // MagicDNS name the target resolved to
	Port   int    `json:"port"`
	Open   bool   `json:"open"`
	Error  string `json:"error,omitempty"` // the target could not be resolved (no probe was made)
}

// securityFacts is the JSON TsNetSecurityResult returns.
type securityFacts struct {
	Self          string         `json:"self"`
	SelfTags      []string       `json:"selfTags"`
	InboundKnown  bool           `json:"inboundKnown"`
	Inbound       []inboundRule  `json:"inbound"`
	TailnetLock   string         `json:"tailnetLock"` // on, off, unknown
	Peers         int            `json:"peers"`
	SharedPeers   []string       `json:"sharedPeers"`
	ExitNodes     []string       `json:"exitNodes"`
	SubnetRouters []subnetRouter `json:"subnetRouters"`
	Probes        []probeResult  `json:"probes"`
}

const (
	maxProbeTargets = 16
	maxProbePorts   = 8
	probeTimeout    = 3 * time.Second
	probeParallel   = 8
)

// parseSecurityRequest validates the request: a bounded number of targets and ports, ports 1..65535.
func parseSecurityRequest(s string) (securityRequest, error) {
	var req securityRequest
	if strings.TrimSpace(s) != "" {
		if err := json.Unmarshal([]byte(s), &req); err != nil {
			return req, fmt.Errorf("invalid request: %v", err)
		}
	}
	if len(req.Targets) > maxProbeTargets {
		return req, fmt.Errorf("at most %d targets", maxProbeTargets)
	}
	if len(req.Ports) > maxProbePorts {
		return req, fmt.Errorf("at most %d ports", maxProbePorts)
	}
	for _, p := range req.Ports {
		if p < 1 || p > 65535 {
			return req, fmt.Errorf("invalid port %d", p)
		}
	}
	for _, t := range req.Targets {
		if strings.TrimSpace(t) == "" || strings.ContainsAny(t, " /\\:@") && !isIPv6Literal(t) {
			return req, fmt.Errorf("invalid target %q", t)
		}
	}
	return req, nil
}

func isIPv6Literal(s string) bool {
	a, err := netip.ParseAddr(strings.TrimSuffix(strings.TrimPrefix(s, "["), "]"))
	return err == nil && a.Is6()
}

// anySourceRanges: sources that mean "every device" (the tailnet's CGNAT and ULA ranges, or everything).
var anySourceRanges = []netip.Prefix{
	netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("fd7a:115c:a1e0::/48"),
}

// isAnySource: does this filter source cover every device of the tailnet?
func isAnySource(src string) bool {
	switch src {
	case "*", "0.0.0.0/0", "::/0":
		return true
	}
	p, err := netip.ParsePrefix(src)
	if err != nil {
		return false
	}
	for _, r := range anySourceRanges {
		if p.Bits() <= r.Bits() && p.Contains(r.Addr()) {
			return true
		}
	}
	return false
}

// analyzeInbound turns the packet filter rules of this node into inbound rules; capability grants (rules without
// destination ports) are not connections and are skipped.
func analyzeInbound(rules []tailcfg.FilterRule) []inboundRule {
	var out []inboundRule
	for _, r := range rules {
		if len(r.DstPorts) == 0 {
			continue
		}
		ir := inboundRule{Src: append([]string(nil), r.SrcIPs...)}
		for _, s := range r.SrcIPs {
			if isAnySource(s) {
				ir.AnySource = true
			}
		}
		seen := map[string]bool{}
		for _, d := range r.DstPorts {
			if d.Ports.First == 0 && d.Ports.Last == 65535 {
				ir.AllPorts = true
			}
			var p string
			if d.Ports.First == d.Ports.Last {
				p = strconv.Itoa(int(d.Ports.First))
			} else {
				p = fmt.Sprintf("%d-%d", d.Ports.First, d.Ports.Last)
			}
			if !seen[p] {
				seen[p] = true
				ir.Ports = append(ir.Ports, p)
			}
		}
		out = append(out, ir)
	}
	return out
}

// securityCheck collects the facts; probes only when the request names targets and ports.
func (n *node) securityCheck(reqJSON string) (string, error) {
	req, err := parseSecurityRequest(reqJSON)
	if err != nil {
		return "", err
	}
	n.mu.Lock()
	closed, started := n.closed, n.started
	n.mu.Unlock()
	if closed {
		return "", errClosed
	}
	if !started {
		return "", errors.New("network is not started")
	}
	lc, err := n.srv.LocalClient()
	if err != nil {
		return "", err
	}
	ctx, cancel := context.WithTimeout(n.ctx, 60*time.Second)
	defer cancel()

	facts := securityFacts{TailnetLock: "unknown", SelfTags: []string{}, Inbound: []inboundRule{}, SharedPeers: []string{},
		ExitNodes: []string{}, SubnetRouters: []subnetRouter{}, Probes: []probeResult{}}
	st, err := lc.Status(ctx)
	if err != nil {
		return "", err
	}
	if st.BackendState != "Running" {
		return "", fmt.Errorf("network is not running (%s)", st.BackendState)
	}
	suffix := st.MagicDNSSuffix
	if st.CurrentTailnet != nil && st.CurrentTailnet.MagicDNSSuffix != "" {
		suffix = st.CurrentTailnet.MagicDNSSuffix
	}
	if st.Self != nil {
		facts.Self = strings.TrimSuffix(st.Self.DNSName, ".")
		if st.Self.Tags != nil {
			facts.SelfTags = st.Self.Tags.AsSlice()
		}
	}
	for _, ps := range st.Peer {
		facts.Peers++
		name := strings.TrimSuffix(ps.DNSName, ".")
		if name == "" {
			name = ps.HostName
		}
		if isSharedPeer(ps.DNSName, suffix, ps.AltSharerUserID != 0, ps.ShareeNode) {
			facts.SharedPeers = append(facts.SharedPeers, name)
		}
		if ps.ExitNodeOption {
			facts.ExitNodes = append(facts.ExitNodes, name)
		}
		if ps.PrimaryRoutes != nil && ps.PrimaryRoutes.Len() > 0 {
			sr := subnetRouter{Name: name}
			for _, r := range ps.PrimaryRoutes.All() {
				sr.Routes = append(sr.Routes, r.String())
			}
			facts.SubnetRouters = append(facts.SubnetRouters, sr)
		}
	}
	sort.Strings(facts.SharedPeers)
	sort.Strings(facts.ExitNodes)
	sort.Slice(facts.SubnetRouters, func(i, j int) bool { return facts.SubnetRouters[i].Name < facts.SubnetRouters[j].Name })

	if rules, err := lc.DebugPacketFilterRules(ctx); err == nil {
		facts.InboundKnown = true
		if in := analyzeInbound(rules); in != nil {
			facts.Inbound = in
		}
	} else {
		n.logf("security check: packet filter not available: %v", err)
	}
	if tl, err := lc.TailnetLockStatus(ctx); err == nil && tl != nil {
		if tl.Enabled {
			facts.TailnetLock = "on"
		} else {
			facts.TailnetLock = "off"
		}
	}
	if len(req.Targets) > 0 && len(req.Ports) > 0 {
		facts.Probes = n.probe(ctx, req)
	}
	b, err := json.Marshal(facts)
	if err != nil {
		return "", err
	}
	return string(b), nil
}

// probe tries a TCP connect from this node to every target and port. Targets are resolved like a forward (tailnet
// peers only, never system DNS); a connection is closed at once, nothing is sent.
func (n *node) probe(ctx context.Context, req securityRequest) []probeResult {
	peers, err := n.peers(ctx)
	results := []probeResult{}
	if err != nil {
		for _, t := range req.Targets {
			results = append(results, probeResult{Target: t, Error: err.Error()})
		}
		return results
	}
	type job struct {
		idx  int
		addr string
	}
	var jobs []job
	for _, t := range req.Targets {
		ip, peer, err := resolvePeer(t, peers, n.opts)
		if err != nil {
			results = append(results, probeResult{Target: t, Error: err.Error()})
			continue
		}
		for _, p := range req.Ports {
			results = append(results, probeResult{Target: t, Name: strings.TrimSuffix(peer.DNSName, "."), Port: p})
			jobs = append(jobs, job{idx: len(results) - 1, addr: net.JoinHostPort(ip.String(), strconv.Itoa(p))})
		}
	}
	var wg sync.WaitGroup
	sem := make(chan struct{}, probeParallel)
	for _, j := range jobs {
		wg.Add(1)
		sem <- struct{}{}
		go func(j job) {
			defer wg.Done()
			defer func() { <-sem }()
			pctx, cancel := context.WithTimeout(ctx, probeTimeout)
			defer cancel()
			c, err := n.srv.Dial(pctx, "tcp", j.addr)
			if err == nil {
				c.Close()
				results[j.idx].Open = true
			}
		}(j)
	}
	wg.Wait()
	return results
}
