package main

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/tailscale/wireguard-go/conn"
	"github.com/tailscale/wireguard-go/device"
	"github.com/tailscale/wireguard-go/tun/netstack"
)

func wgKeys(t *testing.T) (string, string) {
	t.Helper()
	priv, err := wgGenerateKey()
	if err != nil {
		t.Fatal(err)
	}
	pub, err := wgPublicKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	return priv, pub
}

func TestWgPublicKeyKnownVector(t *testing.T) {
	// RFC 7748 section 6.1: Alice's private and public key.
	priv, _ := hexToB64("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
	pub, err := wgPublicKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	want, _ := hexToB64("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
	if pub != want {
		t.Fatalf("public key %s, want %s", pub, want)
	}
	if _, err := wgPublicKey("not a key"); err == nil {
		t.Fatal("invalid key accepted")
	}
}

func hexToB64(h string) (string, error) {
	var b []byte
	for i := 0; i+1 < len(h); i += 2 {
		var v byte
		fmt.Sscanf(h[i:i+2], "%02x", &v)
		b = append(b, v)
	}
	return base64.StdEncoding.EncodeToString(b), nil
}

func TestWgConfigValidation(t *testing.T) {
	priv, pub := wgKeys(t)
	good := func() wgConfig {
		return wgConfig{Kind: "wireguard", PrivateKey: priv, PeerPublicKey: pub, Endpoint: "vpn.example.com:51820",
			Addresses: []string{"10.8.0.2/32"}, AllowedIPs: []string{"10.8.0.0/24"}}
	}
	build := func(c wgConfig) error {
		data, _ := jsonMarshal(c)
		n, err := newWgNode(data)
		if n != nil {
			n.close()
		}
		return err
	}
	if err := build(good()); err != nil {
		t.Fatalf("valid config refused: %v", err)
	}
	cases := map[string]func(*wgConfig){
		"bad private key":   func(c *wgConfig) { c.PrivateKey = "abc" },
		"bad peer key":      func(c *wgConfig) { c.PeerPublicKey = "" },
		"bad psk":           func(c *wgConfig) { c.PresharedKey = "short" },
		"endpoint no port":  func(c *wgConfig) { c.Endpoint = "vpn.example.com" },
		"endpoint option":   func(c *wgConfig) { c.Endpoint = "-oProxy:1" },
		"no address":        func(c *wgConfig) { c.Addresses = nil },
		"no allowed ips":    func(c *wgConfig) { c.AllowedIPs = nil },
		"dns outside":       func(c *wgConfig) { c.DNS = []string{"1.1.1.1"} },
		"bad allowed range": func(c *wgConfig) { c.AllowedIPs = []string{"10.8.0.0/99"} },
	}
	for name, mutate := range cases {
		c := good()
		mutate(&c)
		if err := build(c); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}

func TestWgOwnAddressKeepsHostPart(t *testing.T) {
	priv, pub := wgKeys(t)
	data, _ := jsonMarshal(wgConfig{Kind: "wireguard", PrivateKey: priv, PeerPublicKey: pub, Endpoint: "127.0.0.1:1",
		Addresses: []string{"10.8.0.2/24", "fd00::2/64", "10.8.0.3"}, AllowedIPs: []string{"10.8.0.7/24"}})
	n, err := newWgNode(data)
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	if got := fmt.Sprint(n.addresses); got != "[10.8.0.2 fd00::2 10.8.0.3]" {
		t.Errorf("own addresses %s", got)
	}
	if got := fmt.Sprint(n.allowed); got != "[10.8.0.0/24]" {
		t.Errorf("AllowedIPs %s", got)
	}
}

func TestWgTargetMustBeInAllowedIPs(t *testing.T) {
	priv, pub := wgKeys(t)
	data, _ := jsonMarshal(wgConfig{Kind: "wireguard", PrivateKey: priv, PeerPublicKey: pub, Endpoint: "127.0.0.1:1",
		Addresses: []string{"10.8.0.2"}, AllowedIPs: []string{"10.8.0.0/24", "192.168.10.0/24"}})
	n, err := newWgNode(data)
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	for _, ok := range []string{"10.8.0.1", "192.168.10.20"} {
		if _, err := n.resolveTarget(t.Context(), ok); err != nil {
			t.Errorf("%s refused: %v", ok, err)
		}
	}
	for _, bad := range []string{"192.168.11.1", "8.8.8.8", "127.0.0.1"} {
		if _, err := n.resolveTarget(t.Context(), bad); err == nil {
			t.Errorf("%s accepted outside AllowedIPs", bad)
		}
	}
	// No DNS in the tunnel: a name is refused, never looked up through the system DNS.
	if _, err := n.resolveTarget(t.Context(), "srv01.example.com"); err == nil || !strings.Contains(err.Error(), "DNS") {
		t.Errorf("name without tunnel DNS: %v", err)
	}
}

// TestWgTunnelEndToEnd: a WireGuard "server" (wireguard-go + netstack, in this process) with an echo service on its
// tunnel address; our wgNode connects to it over UDP on loopback, and data goes through a local forward.
func TestWgTunnelEndToEnd(t *testing.T) {
	serverPriv, serverPub := wgKeys(t)
	clientPriv, clientPub := wgKeys(t)

	serverTun, serverNet, err := netstack.CreateNetTUN([]netip.Addr{netip.MustParseAddr("10.9.0.1")}, nil, 1420)
	if err != nil {
		t.Fatal(err)
	}
	serverDev := device.NewDevice(serverTun, conn.NewStdNetBind(), device.NewLogger(device.LogLevelSilent, ""))
	defer serverDev.Close()
	port := freeUDPPort(t)
	clientPort := freeUDPPort(t)
	// Tailscale's wireguard-go does not learn a peer's endpoint from incoming packets (a normal WireGuard server
	// does), so this test server gets the client's address up front.
	if err := serverDev.IpcSet(fmt.Sprintf("private_key=%s\nlisten_port=%d\npublic_key=%s\nendpoint=127.0.0.1:%d\nallowed_ip=10.9.0.2/32\n",
		hexKey(serverPriv), port, hexKey(clientPub), clientPort)); err != nil {
		t.Fatal(err)
	}
	if err := serverDev.Up(); err != nil {
		t.Fatal(err)
	}
	ln, err := serverNet.ListenTCP(&net.TCPAddr{IP: net.ParseIP("10.9.0.1"), Port: 7000})
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() { io.Copy(c, c); c.Close() }()
		}
	}()

	data, _ := jsonMarshal(wgConfig{Kind: "wireguard", PrivateKey: clientPriv, PeerPublicKey: serverPub,
		Endpoint: fmt.Sprintf("127.0.0.1:%d", port), Addresses: []string{"10.9.0.2/24"}, AllowedIPs: []string{"10.9.0.0/24"}, ListenPort: clientPort})
	n, err := newWgNode(data)
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	if err := n.up(15 * time.Second); err != nil {
		t.Fatalf("up: %v", err)
	}
	if st := n.status(); st.State != "Running" {
		t.Fatalf("state %s", st.State)
	}
	if err := n.checkTarget("10.9.0.1:7000"); err != nil {
		t.Fatalf("checkTarget: %v", err)
	}
	if r := n.lastResolved("10.9.0.1:7000"); r.IP != "10.9.0.1" {
		t.Fatalf("resolved %+v", r)
	}
	lport, err := n.addForward("127.0.0.2:0", "10.9.0.1:7000")
	if err != nil {
		t.Fatal(err)
	}
	c, err := net.Dial("tcp", fmt.Sprintf("127.0.0.2:%d", lport))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	c.SetDeadline(time.Now().Add(10 * time.Second))
	if _, err := c.Write([]byte("ping over wireguard")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 19)
	if _, err := io.ReadFull(c, buf); err != nil {
		t.Fatalf("read: %v", err)
	}
	if string(buf) != "ping over wireguard" {
		t.Fatalf("got %q", buf)
	}
	if err := n.removeForward(lport); err != nil {
		t.Fatal(err)
	}
}

func TestWgUpTimesOutWithoutServer(t *testing.T) {
	priv, _ := wgKeys(t)
	_, otherPub := wgKeys(t)
	data, _ := jsonMarshal(wgConfig{Kind: "wireguard", PrivateKey: priv, PeerPublicKey: otherPub,
		Endpoint: fmt.Sprintf("127.0.0.1:%d", freeUDPPort(t)), Addresses: []string{"10.9.0.2"}, AllowedIPs: []string{"10.9.0.0/24"}})
	n, err := newWgNode(data)
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	err = n.up(1500 * time.Millisecond)
	if err == nil || !strings.Contains(err.Error(), "handshake") {
		t.Fatalf("expected a handshake error, got %v", err)
	}
}

func TestForwardAllowsAddedPid(t *testing.T) {
	const self, child = 100, 200
	owner := uint32(child)
	check := func(c net.Conn, pid uint32) (bool, error) { return pid == owner, nil }
	f, err := startForwarder("127.0.0.2:0", "x:1", self, plainDial, t.Logf, check)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if ok, _ := f.ownedByAllowed(nil); ok {
		t.Fatal("child accepted before AllowPid")
	}
	if err := f.AllowPid(child); err != nil {
		t.Fatal(err)
	}
	if ok, _ := f.ownedByAllowed(nil); !ok {
		t.Fatal("child refused after AllowPid")
	}
	if err := f.AllowPid(0); err == nil {
		t.Fatal("pid 0 accepted")
	}
}

func TestIsChildProcess(t *testing.T) {
	if child, err := isChildProcess(uint32(os.Getpid())); err != nil || child {
		t.Fatalf("own process counted as child: %v %v", child, err)
	}
	if child, _ := isChildProcess(uint32(os.Getppid())); child {
		t.Fatal("parent counted as child")
	}
}

func freeUDPPort(t *testing.T) int {
	t.Helper()
	c, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.ParseIP("127.0.0.1")})
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	return c.LocalAddr().(*net.UDPAddr).Port
}

func jsonMarshal(v any) (string, error) {
	b, err := json.Marshal(v)
	return string(b), err
}
