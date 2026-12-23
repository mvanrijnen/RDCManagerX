package main

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/rsa"
	"encoding/json"
	"encoding/pem"
	"io"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
	"golang.org/x/crypto/ssh/agent"
)

// testSSHServer: a minimal SSH server for the tests. It accepts password "pw-<user>" (also via keyboard-interactive
// when kbdOnly), the public key in authorized, and forwards direct-tcpip channels to the requested address.
type testSSHServer struct {
	ln         net.Listener
	config     *ssh.ServerConfig
	authorized ssh.PublicKey
	kbdOnly    bool
	conns      atomic.Int32
	hostKeys   []ssh.Signer
}

func newHostSigner(t *testing.T) ssh.Signer {
	t.Helper()
	_, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	s, err := ssh.NewSignerFromKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func newRSAHostSigner(t *testing.T) ssh.Signer {
	t.Helper()
	priv, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	s, err := ssh.NewSignerFromKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func startTestSSHServer(t *testing.T, hostKeys ...ssh.Signer) *testSSHServer {
	t.Helper()
	s := &testSSHServer{hostKeys: hostKeys}
	s.config = &ssh.ServerConfig{}
	if !s.kbdOnly {
		s.config.PasswordCallback = func(c ssh.ConnMetadata, pw []byte) (*ssh.Permissions, error) {
			if s.kbdOnly {
				return nil, io.EOF
			}
			if string(pw) == "pw-"+c.User() {
				return nil, nil
			}
			return nil, io.EOF
		}
	}
	s.config.KeyboardInteractiveCallback = func(c ssh.ConnMetadata, client ssh.KeyboardInteractiveChallenge) (*ssh.Permissions, error) {
		answers, err := client("", "", []string{"Password: "}, []bool{false})
		if err == nil && len(answers) == 1 && answers[0] == "pw-"+c.User() {
			return nil, nil
		}
		return nil, io.EOF
	}
	s.config.PublicKeyCallback = func(_ ssh.ConnMetadata, key ssh.PublicKey) (*ssh.Permissions, error) {
		if s.authorized != nil && string(key.Marshal()) == string(s.authorized.Marshal()) {
			return nil, nil
		}
		return nil, io.EOF
	}
	for _, k := range hostKeys {
		s.config.AddHostKey(k)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	s.ln = ln
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go s.serve(c)
		}
	}()
	return s
}

func (s *testSSHServer) port() int { return s.ln.Addr().(*net.TCPAddr).Port }

func (s *testSSHServer) serve(c net.Conn) {
	sc, chans, reqs, err := ssh.NewServerConn(c, s.config)
	if err != nil {
		c.Close()
		return
	}
	s.conns.Add(1)
	defer sc.Close()
	go func() {
		for r := range reqs {
			if r.WantReply {
				r.Reply(r.Type == "keepalive@openssh.com", nil)
			}
		}
	}()
	for nc := range chans {
		if nc.ChannelType() != "direct-tcpip" {
			nc.Reject(ssh.UnknownChannelType, "")
			continue
		}
		var req struct {
			Host       string
			Port       uint32
			OriginHost string
			OriginPort uint32
		}
		if err := ssh.Unmarshal(nc.ExtraData(), &req); err != nil {
			nc.Reject(ssh.ConnectionFailed, "bad request")
			continue
		}
		target, err := net.Dial("tcp", net.JoinHostPort(req.Host, strconv.Itoa(int(req.Port))))
		if err != nil {
			nc.Reject(ssh.ConnectionFailed, err.Error())
			continue
		}
		ch, creqs, err := nc.Accept()
		if err != nil {
			target.Close()
			continue
		}
		go ssh.DiscardRequests(creqs)
		go func() {
			go func() { io.Copy(ch, target); ch.CloseWrite() }()
			io.Copy(target, ch)
			target.Close()
			ch.Close()
		}()
	}
}

func startEcho(t *testing.T) string {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() { io.Copy(c, c); c.Close() }()
		}
	}()
	return ln.Addr().String()
}

// useKnownHosts points the bridge at a known_hosts file in a temp folder for the test.
func useKnownHosts(t *testing.T, content string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), ".ssh", "known_hosts")
	if content != "" {
		os.MkdirAll(filepath.Dir(path), 0o700)
		if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	old := sshKnownHostsPath
	sshKnownHostsPath = func() (string, error) { return path, nil }
	t.Cleanup(func() { sshKnownHostsPath = old })
	return path
}

func knownLine(port int, key ssh.PublicKey) string {
	return "[127.0.0.1]:" + strconv.Itoa(port) + " " + strings.TrimSpace(string(ssh.MarshalAuthorizedKey(key))) + "\n"
}

func sshConfigJSON(t *testing.T, cfg map[string]any) string {
	t.Helper()
	cfg["kind"] = "ssh"
	b, err := json.Marshal(cfg)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func echoThrough(t *testing.T, n bridgeNode, target string) {
	t.Helper()
	port, err := n.addForward("127.0.0.2:0", target)
	if err != nil {
		t.Fatalf("addForward: %v", err)
	}
	c, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.2", strconv.Itoa(port)), 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	c.SetDeadline(time.Now().Add(10 * time.Second))
	if _, err := c.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 4)
	if _, err := io.ReadFull(c, buf); err != nil || string(buf) != "ping" {
		t.Fatalf("echo through the jump host: %q, %v", buf, err)
	}
}

func TestSSHConfigValidation(t *testing.T) {
	cases := []struct {
		cfg  map[string]any
		want string
	}{
		{map[string]any{"host": "-oProxyCommand=x", "user": "u", "auth": "agent"}, "ongeldige jumphost"},
		{map[string]any{"host": "bastion", "user": "", "auth": "agent"}, "gebruikersnaam"},
		{map[string]any{"host": "bastion", "user": "-u", "auth": "agent"}, "gebruikersnaam"},
		{map[string]any{"host": "bastion", "user": "u", "auth": "password"}, "wachtwoord"},
		{map[string]any{"host": "bastion", "user": "u", "auth": "key", "keyFile": `\\server\share\id`}, "lokaal"},
		{map[string]any{"host": "bastion", "user": "u", "auth": "key", "keyFile": `id_ed25519`}, "lokaal"},
		{map[string]any{"host": "bastion", "user": "u", "auth": "telepathy"}, "aanmeldmethode"},
		{map[string]any{"host": "bastion", "port": 70000, "user": "u", "auth": "agent"}, "poort"},
		{map[string]any{"host": "bastion", "user": "u", "auth": "agent", "approvedHostKey": "MD5:aa"}, "vingerafdruk"},
		{map[string]any{"host": "bastion host", "user": "u", "auth": "agent"}, "ongeldige jumphost"},
		{map[string]any{"host": "bastion:2222", "user": "u", "auth": "agent"}, "ongeldige jumphost"},
	}
	for _, c := range cases {
		_, err := parseSSHConfig(sshConfigJSON(t, c.cfg))
		if err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%v: got %v, want error containing %q", c.cfg, err, c.want)
		}
	}
	cfg, err := parseSSHConfig(sshConfigJSON(t, map[string]any{"host": "[fd00::1]", "user": "u", "auth": "key", "keyFile": `C:\Users\u\.ssh\id_ed25519`}))
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Host != "fd00::1" || cfg.Port != 22 || cfg.KeepAlive != sshDefaultKeepAlive {
		t.Fatalf("defaults: %+v", cfg)
	}
}

func TestSSHProbeHostKey(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	probe := func() sshHostKeyInfo {
		return sshProbe(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "u"}))
	}
	useKnownHosts(t, "")
	info := probe()
	if info.Status != "unknown" || info.Fingerprint != ssh.FingerprintSHA256(host.PublicKey()) || info.KeyType != ssh.KeyAlgoED25519 {
		t.Fatalf("no known_hosts: %+v", info)
	}
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	if info := probe(); info.Status != "known" {
		t.Fatalf("known: %+v", info)
	}
	useKnownHosts(t, knownLine(srv.port(), newHostSigner(t).PublicKey()))
	if info := probe(); info.Status != "changed" {
		t.Fatalf("changed: %+v", info)
	}
	if info := sshProbe(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": 1, "user": "u"})); info.Status != "error" {
		t.Fatalf("closed port: %+v", info)
	}
}

func TestSSHProbeOtherKeyTypeIsNotChanged(t *testing.T) {
	// The server has an RSA and an Ed25519 key; known_hosts only has the RSA one. The client prefers Ed25519 at first:
	// that must not count as a changed key.
	rsaKey := newRSAHostSigner(t)
	srv := startTestSSHServer(t, newHostSigner(t), rsaKey)
	useKnownHosts(t, knownLine(srv.port(), rsaKey.PublicKey()))
	info := sshProbe(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "u"}))
	if info.Status != "known" || info.KeyType != ssh.KeyAlgoRSA {
		t.Fatalf("got %+v", info)
	}
}

func TestSSHPasswordApprovedHostKeyAndForward(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	echo := startEcho(t)
	kh := useKnownHosts(t, "")

	// Unknown key, not approved: refused before authentication.
	n, err := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "alice", "auth": "password", "password": "pw-alice"}))
	if err != nil {
		t.Fatal(err)
	}
	if err := n.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "onbekend") {
		t.Fatalf("unapproved key: %v", err)
	}
	n.close()

	// Approved by fingerprint: connects, adds the key to known_hosts and forwards.
	n, err = newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "alice", "auth": "password", "password": "pw-alice",
		"approvedHostKey": ssh.FingerprintSHA256(host.PublicKey())}))
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	data, _ := os.ReadFile(kh)
	if !strings.Contains(string(data), strings.TrimSpace(string(ssh.MarshalAuthorizedKey(host.PublicKey())))) {
		t.Fatalf("known_hosts not updated: %q", data)
	}
	if err := n.checkTarget(echo); err != nil {
		t.Fatal(err)
	}
	if got := n.lastResolved(echo).Name; got != "127.0.0.1" {
		t.Fatalf("resolved %q", got)
	}
	echoThrough(t, n, echo)
	if n.status().State != "Running" {
		t.Fatalf("state %s", n.status().State)
	}
	// An unreachable target is reported by the jump host.
	if err := n.checkTarget("127.0.0.1:1"); err == nil || !strings.Contains(err.Error(), "kan 127.0.0.1:1 niet bereiken") {
		t.Fatalf("unreachable target: %v", err)
	}
}

func TestSSHWrongPasswordAndChangedKey(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "bob", "auth": "password", "password": "wrong"}))
	if err := n.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "geweigerd") {
		t.Fatalf("wrong password: %v", err)
	}
	n.close()

	useKnownHosts(t, knownLine(srv.port(), newHostSigner(t).PublicKey()))
	// Even an "approved" fingerprint does not override a changed key.
	n, _ = newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "bob", "auth": "password", "password": "pw-bob",
		"approvedHostKey": ssh.FingerprintSHA256(host.PublicKey())}))
	if err := n.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "GEWIJZIGD") {
		t.Fatalf("changed key: %v", err)
	}
	n.close()
}

func TestSSHKeyboardInteractivePassword(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	srv.kbdOnly = true
	echo := startEcho(t)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "carol", "auth": "password", "password": "pw-carol"}))
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	echoThrough(t, n, echo)
}

func writeKeyFile(t *testing.T, passphrase string) (string, ssh.PublicKey) {
	t.Helper()
	_, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	var block *pem.Block
	if passphrase == "" {
		block, err = ssh.MarshalPrivateKey(priv, "")
	} else {
		block, err = ssh.MarshalPrivateKeyWithPassphrase(priv, "", []byte(passphrase))
	}
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "id_test")
	if err := os.WriteFile(path, pem.EncodeToMemory(block), 0o600); err != nil {
		t.Fatal(err)
	}
	pub, _ := ssh.NewPublicKey(priv.Public())
	return path, pub
}

func TestSSHKeyFileWithPassphrase(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	echo := startEcho(t)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	secret := "correct" + "-horse"
	keyFile, pub := writeKeyFile(t, secret)
	srv.authorized = pub

	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "dave", "auth": "key", "keyFile": keyFile}))
	if err := n.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "wachtwoordzin") {
		t.Fatalf("missing passphrase: %v", err)
	}
	n.close()

	n, _ = newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "dave", "auth": "key", "keyFile": keyFile, "passphrase": "wrong"}))
	if err := n.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "wachtwoordzin") {
		t.Fatalf("wrong passphrase: %v", err)
	}
	n.close()

	n, _ = newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "dave", "auth": "key", "keyFile": keyFile, "passphrase": secret}))
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	echoThrough(t, n, echo)
}

func TestSSHAgent(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	echo := startEcho(t)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	_, priv, _ := ed25519.GenerateKey(rand.Reader)
	keyring := agent.NewKeyring()
	if err := keyring.Add(agent.AddedKey{PrivateKey: priv}); err != nil {
		t.Fatal(err)
	}
	pub, _ := ssh.NewPublicKey(priv.Public())
	srv.authorized = pub
	old := sshAgentDial
	sshAgentDial = func() (io.ReadWriteCloser, error) {
		a, b := net.Pipe()
		go agent.ServeAgent(keyring, b)
		return a, nil
	}
	t.Cleanup(func() { sshAgentDial = old })

	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "erin", "auth": "agent"}))
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	echoThrough(t, n, echo)
}

func TestSSHReconnectsAfterLostConnection(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	echo := startEcho(t)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "frank", "auth": "password", "password": "pw-frank"}))
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	n.mu.Lock()
	c := n.client
	n.mu.Unlock()
	n.dropClient(c)
	if err := n.checkTarget(echo); err != nil {
		t.Fatalf("after reconnect: %v", err)
	}
	if got := srv.conns.Load(); got != 2 {
		t.Fatalf("server saw %d connections, want 2", got)
	}
}

func TestSSHCloseRefusesFurtherUse(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	n, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "gina", "auth": "password", "password": "pw-gina"}))
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	n.close()
	if _, err := n.addForward("127.0.0.2:0", "127.0.0.1:3389"); err == nil {
		t.Fatal("forward after close")
	}
	if n.status().State != "Closed" {
		t.Fatalf("state %s", n.status().State)
	}
	if _, err := n.addForward("127.0.0.2:0", "-oProxyCommand=calc:3389"); err == nil {
		t.Fatal("invalid target accepted")
	}
}

func TestSSHWaitingForReconnectCanBeCancelled(t *testing.T) {
	n, err := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": 1, "user": "gina", "auth": "password", "password": "pw-gina"}))
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	n.running = true
	n.dialSem <- struct{}{} // another connection is reconnecting to a jump host that does not answer
	ctx, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	start := time.Now()
	if _, err := n.currentClient(ctx); err == nil {
		t.Fatal("no error")
	}
	if d := time.Since(start); d > 2*time.Second {
		t.Fatalf("waited %v", d)
	}
}
