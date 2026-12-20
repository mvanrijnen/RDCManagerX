package main

import (
	"testing"

	"tailscale.com/tailcfg"
)

func TestIsAnySource(t *testing.T) {
	for _, s := range []string{"*", "0.0.0.0/0", "::/0", "100.64.0.0/10", "100.0.0.0/8", "fd7a:115c:a1e0::/48"} {
		if !isAnySource(s) {
			t.Errorf("%s should cover every device", s)
		}
	}
	for _, s := range []string{"100.101.102.103", "100.101.102.103/32", "100.64.0.0/11", "fd7a:115c:a1e0::1/128", "tag:x", ""} {
		if isAnySource(s) {
			t.Errorf("%s should not cover every device", s)
		}
	}
}

func TestAnalyzeInboundAllowAll(t *testing.T) {
	rules := []tailcfg.FilterRule{
		{SrcIPs: []string{"*"}, DstPorts: []tailcfg.NetPortRange{{IP: "*", Ports: tailcfg.PortRange{First: 0, Last: 65535}}}},
	}
	in := analyzeInbound(rules)
	if len(in) != 1 || !in[0].AnySource || !in[0].AllPorts || in[0].Ports[0] != "0-65535" {
		t.Fatalf("allow-all not recognised: %+v", in)
	}
}

func TestAnalyzeInboundRestricted(t *testing.T) {
	rules := []tailcfg.FilterRule{
		// One admin device on RDP and SSH (both destination addresses of this node): not any source, not all ports.
		{SrcIPs: []string{"100.101.102.103/32"}, DstPorts: []tailcfg.NetPortRange{
			{IP: "100.80.0.1/32", Ports: tailcfg.PortRange{First: 3389, Last: 3389}},
			{IP: "fd7a:115c:a1e0::1/128", Ports: tailcfg.PortRange{First: 3389, Last: 3389}},
			{IP: "100.80.0.1/32", Ports: tailcfg.PortRange{First: 22, Last: 22}},
		}},
		// A capability grant is no connection.
		{SrcIPs: []string{"*"}},
	}
	in := analyzeInbound(rules)
	if len(in) != 1 {
		t.Fatalf("want 1 inbound rule, got %+v", in)
	}
	if in[0].AnySource || in[0].AllPorts {
		t.Fatalf("restricted rule flagged: %+v", in[0])
	}
	if len(in[0].Ports) != 2 || in[0].Ports[0] != "3389" || in[0].Ports[1] != "22" {
		t.Fatalf("ports not deduplicated: %v", in[0].Ports)
	}
	if analyzeInbound(nil) != nil {
		t.Fatal("no rules must give no inbound rules")
	}
}

func TestParseSecurityRequest(t *testing.T) {
	if _, err := parseSecurityRequest(""); err != nil {
		t.Fatalf("empty request: %v", err)
	}
	req, err := parseSecurityRequest(`{"targets":["srv01","100.101.102.103","fd7a:115c:a1e0::5"],"ports":[22,445,5985]}`)
	if err != nil || len(req.Targets) != 3 || len(req.Ports) != 3 {
		t.Fatalf("valid request refused: %v %+v", err, req)
	}
	for _, bad := range []string{
		`{"ports":[0]}`,
		`{"ports":[65536]}`,
		`{"ports":[1,2,3,4,5,6,7,8,9]}`,
		`{"targets":["a b"]}`,
		`{"targets":["srv:22"]}`,
		`{"targets":["user@srv"]}`,
		`{"targets":[""]}`,
		`{"targets":["a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q"]}`,
		`not json`,
	} {
		if _, err := parseSecurityRequest(bad); err == nil {
			t.Errorf("accepted %s", bad)
		}
	}
}
