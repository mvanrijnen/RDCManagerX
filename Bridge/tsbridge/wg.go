package main

// A plain WireGuard tunnel (issue #8), next to the Tailscale nodes and behind the same C API: TsNetCreate with
// "kind":"wireguard". wireguard-go (Tailscale's fork, already a dependency of tsnet) runs with a userspace network
// stack (tun/netstack): no driver, no admin rights, no routes or DNS changes on the PC. Only the local forwards use
// the tunnel.
//
// Security, as for Tailscale:
//   - the forwards bind loopback only and accept only our own process (plus child processes the caller allows);
//   - a target must lie inside the peer's AllowedIPs; a name is resolved only through the DNS servers configured
//     for the tunnel (through the tunnel), never through the system DNS;
//   - the private key and preshared key only come in through the config JSON and are never logged (redactor).

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/tailscale/wireguard-go/conn"
	"github.com/tailscale/wireguard-go/device"
	"github.com/tailscale/wireguard-go/tun/netstack"
	"golang.org/x/crypto/curve25519"
)

// wgConfig is the JSON TsNetCreate gets for kind "wireguard".
type wgConfig struct {
	Kind          string   `json:"kind"`
	PrivateKey    string   `json:"privateKey"`    // base64, 32 bytes
	PeerPublicKey string   `json:"peerPublicKey"` // base64, 32 bytes
	PresharedKey  string   `json:"presharedKey"`  // base64, 32 bytes; optional
	Endpoint      string   `json:"endpoint"`      // host:port of the WireGuard server
	Addresses     []string `json:"addresses"`     // own tunnel addresses (CIDR or plain address)
	AllowedIPs    []string `json:"allowedIps"`    // what the peer serves (CIDR)
	DNS           []string `json:"dns"`           // DNS servers inside the tunnel; optional
	KeepAlive     int      `json:"keepAlive"`     // seconds; 0 = 25 (also starts the handshake at once)
	MTU           int      `json:"mtu"`           // 0 = 1420
	ListenPort    int      `json:"listenPort"`    // own UDP port; 0 = a free one (normal for a client)
	LogFile       string   `json:"logFile"`
}

const (
	wgDefaultKeepAlive = 25
	wgDefaultMTU       = 1420
	// A handshake older than this (keepalive keeps it fresh) means the server no longer answers.
	wgHandshakeStale = 3 * time.Minute
)

type wgNode struct {
	cfg       wgConfig
	allowed   []netip.Prefix
	dns       []netip.Addr
	addresses []netip.Addr
	logf      func(string, ...any)
	closer    func()
	ctx       context.Context
	cancel    context.CancelFunc

	mu       sync.Mutex
	dev      *device.Device
	tnet     *netstack.Net
	lastErr  string
	started  bool
	running  bool
	closed   bool
	resolved map[string]resolvedTarget
	forwards map[int]*Forwarder
}

func decodeKey(name, value string, optional bool) ([]byte, error) {
	if value == "" && optional {
		return nil, nil
	}
	b, err := base64.StdEncoding.DecodeString(strings.TrimSpace(value))
	if err != nil || len(b) != 32 {
		return nil, fmt.Errorf("%s is geen geldige WireGuard-sleutel (base64, 32 bytes)", name)
	}
	return b, nil
}

func parsePrefixes(values []string, what string) ([]netip.Prefix, error) {
	var result []netip.Prefix
	for _, v := range values {
		v = strings.TrimSpace(v)
		if v == "" {
			continue
		}
		var p netip.Prefix
		var err error
		if strings.Contains(v, "/") {
			p, err = netip.ParsePrefix(v)
		} else {
			var a netip.Addr
			a, err = netip.ParseAddr(v)
			if err == nil {
				p = netip.PrefixFrom(a, a.BitLen())
			}
		}
		if err != nil {
			return nil, fmt.Errorf("ongeldig %s %q", what, v)
		}
		result = append(result, p)
	}
	return result, nil
}

// validateEndpoint: host:port with a port in range; the host is resolved by the system (it lies outside the tunnel).
func validateEndpoint(endpoint string) error {
	host, port, err := net.SplitHostPort(endpoint)
	if err != nil || host == "" {
		return fmt.Errorf("ongeldig endpoint %q (verwacht host:poort)", endpoint)
	}
	p, err := strconv.Atoi(port)
	if err != nil || p < 1 || p > 65535 {
		return fmt.Errorf("ongeldige poort in endpoint %q", endpoint)
	}
	if strings.HasPrefix(host, "-") {
		return fmt.Errorf("ongeldig endpoint %q", endpoint)
	}
	return nil
}

func newWgNode(configJSON string) (*wgNode, error) {
	var cfg wgConfig
	if err := json.Unmarshal([]byte(configJSON), &cfg); err != nil {
		return nil, fmt.Errorf("ongeldige configuratie: %v", err)
	}
	if _, err := decodeKey("De private sleutel", cfg.PrivateKey, false); err != nil {
		return nil, err
	}
	if _, err := decodeKey("De publieke sleutel van de server", cfg.PeerPublicKey, false); err != nil {
		return nil, err
	}
	if _, err := decodeKey("De preshared key", cfg.PresharedKey, true); err != nil {
		return nil, err
	}
	if err := validateEndpoint(cfg.Endpoint); err != nil {
		return nil, err
	}
	own, err := parsePrefixes(cfg.Addresses, "tunneladres")
	if err != nil {
		return nil, err
	}
	if len(own) == 0 {
		return nil, errors.New("geen eigen tunneladres opgegeven")
	}
	allowed, err := parsePrefixes(cfg.AllowedIPs, "AllowedIPs-bereik")
	if err != nil {
		return nil, err
	}
	if len(allowed) == 0 {
		return nil, errors.New("geen AllowedIPs opgegeven")
	}
	// Only the ranges: masking an own address like 10.8.0.2/24 would turn it into 10.8.0.0 (#76).
	for i := range allowed {
		allowed[i] = allowed[i].Masked()
	}
	var dns []netip.Addr
	for _, d := range cfg.DNS {
		d = strings.TrimSpace(d)
		if d == "" {
			continue
		}
		a, err := netip.ParseAddr(d)
		if err != nil {
			return nil, fmt.Errorf("ongeldige DNS-server %q", d)
		}
		// The DNS server is asked through the tunnel, so it must lie inside the tunnel.
		if !inPrefixes(a, allowed) {
			return nil, fmt.Errorf("DNS-server %s ligt niet binnen AllowedIPs", a)
		}
		dns = append(dns, a)
	}
	if cfg.KeepAlive <= 0 {
		cfg.KeepAlive = wgDefaultKeepAlive
	}
	if cfg.KeepAlive > 3600 {
		cfg.KeepAlive = 3600
	}
	if cfg.MTU <= 0 {
		cfg.MTU = wgDefaultMTU
	}
	if cfg.ListenPort < 0 || cfg.ListenPort > 65535 {
		return nil, fmt.Errorf("ongeldige luisterpoort %d", cfg.ListenPort)
	}
	if cfg.MTU < 1280 || cfg.MTU > 9000 {
		return nil, fmt.Errorf("ongeldige MTU %d", cfg.MTU)
	}
	var addresses []netip.Addr
	for _, p := range own {
		addresses = append(addresses, p.Addr())
	}
	logf, closer := makeLogger(cfg.LogFile, newRedactor(cfg.PrivateKey, cfg.PresharedKey))
	ctx, cancel := context.WithCancel(context.Background())
	return &wgNode{cfg: cfg, allowed: allowed, dns: dns, addresses: addresses, logf: logf, closer: closer, ctx: ctx, cancel: cancel,
		forwards: map[int]*Forwarder{}}, nil
}

func inPrefixes(a netip.Addr, prefixes []netip.Prefix) bool {
	a = a.Unmap()
	for _, p := range prefixes {
		if p.Contains(a) {
			return true
		}
	}
	return false
}

func hexKey(b64 string) string {
	b, _ := base64.StdEncoding.DecodeString(strings.TrimSpace(b64))
	s := hex.EncodeToString(b)
	clear(b)
	return s
}

// resolveEndpoint: the WireGuard server itself is outside the tunnel, so the system resolver is right here.
func resolveEndpoint(ctx context.Context, endpoint string) (string, error) {
	host, port, _ := net.SplitHostPort(endpoint)
	if a, err := netip.ParseAddr(host); err == nil {
		return netip.AddrPortFrom(a.Unmap(), mustPort(port)).String(), nil
	}
	addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
	if err != nil || len(addrs) == 0 {
		return "", fmt.Errorf("endpoint %s kon niet worden opgezocht: %v", host, err)
	}
	// Prefer IPv4 (the bind listens on both, but many servers only publish an A record that works).
	pick := addrs[0]
	for _, a := range addrs {
		if a.Unmap().Is4() {
			pick = a
			break
		}
	}
	return netip.AddrPortFrom(pick.Unmap(), mustPort(port)).String(), nil
}

func mustPort(s string) uint16 {
	p, _ := strconv.Atoi(s)
	return uint16(p)
}

func (n *wgNode) setErr(err error) {
	n.mu.Lock()
	if err == nil {
		n.lastErr = ""
	} else {
		n.lastErr = err.Error()
	}
	n.mu.Unlock()
}

func (n *wgNode) lastError() string {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.lastErr
}

// up creates the device and waits for the first handshake with the server.
func (n *wgNode) up(timeout time.Duration) error {
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		return errClosed
	}
	n.started = true
	n.mu.Unlock()

	err := n.start(timeout)
	if err != nil && n.ctx.Err() != nil {
		err = errClosed
	}
	n.setErr(err)
	return err
}

func (n *wgNode) start(timeout time.Duration) error {
	ctx, cancel := context.WithTimeout(n.ctx, timeout)
	defer cancel()
	endpoint, err := resolveEndpoint(ctx, n.cfg.Endpoint)
	if err != nil {
		return err
	}
	tunDev, tnet, err := netstack.CreateNetTUN(n.addresses, n.dns, n.cfg.MTU)
	if err != nil {
		return err
	}
	logger := &device.Logger{
		Verbosef: func(format string, args ...any) { n.logf("wg: "+format, args...) },
		Errorf:   func(format string, args ...any) { n.logf("wg error: "+format, args...) },
	}
	dev := device.NewDevice(tunDev, conn.NewStdNetBind(), logger)
	var b strings.Builder
	fmt.Fprintf(&b, "private_key=%s\n", hexKey(n.cfg.PrivateKey))
	if n.cfg.ListenPort > 0 {
		fmt.Fprintf(&b, "listen_port=%d\n", n.cfg.ListenPort)
	}
	fmt.Fprintf(&b, "public_key=%s\n", hexKey(n.cfg.PeerPublicKey))
	if n.cfg.PresharedKey != "" {
		fmt.Fprintf(&b, "preshared_key=%s\n", hexKey(n.cfg.PresharedKey))
	}
	fmt.Fprintf(&b, "endpoint=%s\n", endpoint)
	fmt.Fprintf(&b, "persistent_keepalive_interval=%d\n", n.cfg.KeepAlive)
	for _, p := range n.allowed {
		fmt.Fprintf(&b, "allowed_ip=%s\n", p.String())
	}
	uapi := b.String()
	err = dev.IpcSet(uapi)
	clear([]byte(uapi)) // best effort: a Go string cannot really be wiped
	if err != nil {
		dev.Close()
		return fmt.Errorf("WireGuard-configuratie geweigerd: %v", err)
	}
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		dev.Close()
		return errClosed
	}
	n.dev, n.tnet = dev, tnet
	n.mu.Unlock()
	if err := dev.Up(); err != nil {
		return err
	}
	n.logf("tunnel naar %s gestart, wachten op handshake", endpoint)
	// The keepalive starts the handshake at once; wait until the server answered.
	tick := time.NewTicker(200 * time.Millisecond)
	defer tick.Stop()
	for {
		if age, ok := n.handshakeAge(); ok && age < wgHandshakeStale {
			n.mu.Lock()
			n.running = true
			n.mu.Unlock()
			n.logf("handshake gelukt")
			return nil
		}
		select {
		case <-ctx.Done():
			if n.ctx.Err() != nil {
				return errClosed
			}
			return fmt.Errorf("geen handshake met de WireGuard-server %s binnen %v: controleer endpoint, sleutels en of de publieke sleutel van deze pc op de server staat", n.cfg.Endpoint, timeout.Round(time.Second))
		case <-tick.C:
		}
	}
}

// handshakeAge: time since the last handshake with the peer; false when there was none yet.
func (n *wgNode) handshakeAge() (time.Duration, bool) {
	n.mu.Lock()
	dev := n.dev
	n.mu.Unlock()
	if dev == nil {
		return 0, false
	}
	state, err := dev.IpcGet()
	if err != nil {
		return 0, false
	}
	var secs, nsecs int64
	for _, line := range strings.Split(state, "\n") {
		if v, ok := strings.CutPrefix(line, "last_handshake_time_sec="); ok {
			secs, _ = strconv.ParseInt(v, 10, 64)
		} else if v, ok := strings.CutPrefix(line, "last_handshake_time_nsec="); ok {
			nsecs, _ = strconv.ParseInt(v, 10, 64)
		}
	}
	if secs == 0 && nsecs == 0 {
		return 0, false
	}
	return time.Since(time.Unix(secs, nsecs)), true
}

func (n *wgNode) status() nodeStatus {
	st := nodeStatus{State: "NoState", LastError: n.lastError()}
	n.mu.Lock()
	started, running, closed := n.started, n.running, n.closed
	n.mu.Unlock()
	switch {
	case closed:
		st.State = "Closed"
	case running:
		st.State = "Running"
	case started:
		st.State = "Starting"
	}
	for _, a := range n.addresses {
		st.IPs = append(st.IPs, a.String())
	}
	return st
}

// resolveTarget: an address inside AllowedIPs, or a name resolved by the tunnel's DNS servers (never the system DNS).
func (n *wgNode) resolveTarget(ctx context.Context, host string) (netip.Addr, error) {
	host = strings.Trim(host, "[]")
	if a, err := netip.ParseAddr(host); err == nil {
		if !inPrefixes(a, n.allowed) {
			return netip.Addr{}, fmt.Errorf("%s ligt niet binnen de AllowedIPs van de tunnel", a)
		}
		return a.Unmap(), nil
	}
	if len(n.dns) == 0 {
		return netip.Addr{}, fmt.Errorf("%q is een naam, maar de tunnel heeft geen DNS-server: vul een DNS-server in de tunnel in of gebruik het IP-adres", host)
	}
	n.mu.Lock()
	tnet := n.tnet
	n.mu.Unlock()
	if tnet == nil {
		return netip.Addr{}, errClosed
	}
	addrs, err := tnet.LookupContextHost(ctx, host)
	if err != nil {
		return netip.Addr{}, fmt.Errorf("%s niet gevonden via de DNS in de tunnel: %v", host, err)
	}
	for _, s := range addrs {
		if a, err := netip.ParseAddr(s); err == nil && inPrefixes(a, n.allowed) {
			return a.Unmap(), nil
		}
	}
	return netip.Addr{}, fmt.Errorf("%s verwijst naar een adres buiten de AllowedIPs van de tunnel", host)
}

func (n *wgNode) dialTunnel(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	ip, err := n.resolveTarget(ctx, host)
	if err != nil {
		return nil, err
	}
	n.mu.Lock()
	tnet := n.tnet
	n.mu.Unlock()
	if tnet == nil {
		return nil, errClosed
	}
	return tnet.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
}

func (n *wgNode) checkTarget(address string) error {
	host, _, err := net.SplitHostPort(address)
	if err != nil {
		return err
	}
	if age, ok := n.handshakeAge(); !ok || age > wgHandshakeStale {
		return errOffline{msg: fmt.Sprintf("de WireGuard-server %s antwoordt niet (geen recente handshake)", n.cfg.Endpoint)}
	}
	ctx, cancel := context.WithTimeout(n.ctx, 5*time.Second)
	defer cancel()
	ip, err := n.resolveTarget(ctx, host)
	if err != nil {
		return err
	}
	n.mu.Lock()
	if n.resolved == nil || len(n.resolved) >= maxResolved {
		n.resolved = map[string]resolvedTarget{}
	}
	name := ""
	if _, perr := netip.ParseAddr(strings.Trim(host, "[]")); perr != nil {
		name = strings.TrimSuffix(host, ".")
	}
	n.resolved[address] = resolvedTarget{Name: name, IP: ip.String()}
	n.mu.Unlock()
	return nil
}

func (n *wgNode) lastResolved(address string) resolvedTarget {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.resolved[address]
}

func (n *wgNode) addForward(localAddr, target string) (int, error) {
	n.mu.Lock()
	closed := n.closed
	n.mu.Unlock()
	if closed {
		return 0, errClosed
	}
	f, err := StartForwarder(localAddr, target, uint32(os.Getpid()), n.dialTunnel, n.logf)
	if err != nil {
		return 0, err
	}
	n.mu.Lock()
	n.forwards[f.Port()] = f
	n.mu.Unlock()
	n.logf("forward %s:%d -> %s", localAddr, f.Port(), target)
	return f.Port(), nil
}

func (n *wgNode) forward(port int) *Forwarder {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.forwards[port]
}

func (n *wgNode) removeForward(port int) error {
	n.mu.Lock()
	f, ok := n.forwards[port]
	delete(n.forwards, port)
	if ok {
		inUse := false
		for _, other := range n.forwards {
			if other.Target == f.Target {
				inUse = true
				break
			}
		}
		if !inUse {
			delete(n.resolved, f.Target)
		}
	}
	n.mu.Unlock()
	if !ok {
		return errNotFound
	}
	return f.Close()
}

func (n *wgNode) close() {
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		return
	}
	n.closed = true
	fwds := n.forwards
	n.forwards = map[int]*Forwarder{}
	dev := n.dev
	n.dev, n.tnet = nil, nil
	n.mu.Unlock()

	n.cancel()
	for _, f := range fwds {
		f.Close()
	}
	if dev != nil {
		dev.Close()
	}
	n.closer()
}

// wgGenerateKey: a new private key (base64), clamped as WireGuard expects.
func wgGenerateKey() (string, error) {
	var k [32]byte
	if _, err := rand.Read(k[:]); err != nil {
		return "", err
	}
	k[0] &= 248
	k[31] = (k[31] & 127) | 64
	s := base64.StdEncoding.EncodeToString(k[:])
	clear(k[:])
	return s, nil
}

// wgPublicKey: the public key (base64) of a private key (base64).
func wgPublicKey(private string) (string, error) {
	k, err := decodeKey("De private sleutel", private, false)
	if err != nil {
		return "", err
	}
	defer clear(k)
	pub, err := curve25519.X25519(k, curve25519.Basepoint)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(pub), nil
}
