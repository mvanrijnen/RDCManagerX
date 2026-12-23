package main

// An SSH jump host (bastion) as a route (issue #49), next to the Tailscale nodes and WireGuard tunnels and behind
// the same C API: TsNetCreate with "kind":"ssh". The bridge logs on to the jump host with golang.org/x/crypto/ssh and
// every local forward opens a direct-tcpip channel ("ssh -W") to its target. No ssh.exe -L: that would open a
// localhost port every process on the PC could use (#44).
//
// Security:
//   - the forwards bind loopback only and accept only our own process (plus child processes the caller allows);
//   - the jump host's key is checked against the user's known_hosts (%USERPROFILE%\.ssh\known_hosts, the file
//     ssh.exe uses too). An unknown key is only accepted when the caller passes its fingerprint as approved (the user
//     saw it first, see TsSshProbeHostKey); it is then added to known_hosts. A changed key is always refused;
//   - authentication happens only after the host key is verified (SSH protocol order), so a password never goes to a
//     server with an unexpected key;
//   - the password and key passphrase only come in through the config JSON and are never logged (redactor);
//   - the key file must be a local absolute path (never UNC: it would be read over SMB).

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
	"golang.org/x/crypto/ssh/agent"
	"golang.org/x/crypto/ssh/knownhosts"
)

// sshConfig is the JSON TsNetCreate gets for kind "ssh".
type sshConfig struct {
	Kind            string `json:"kind"`
	Host            string `json:"host"`            // jump host name or address
	Port            int    `json:"port"`            // 0 = 22
	User            string `json:"user"`            // required
	Auth            string `json:"auth"`            // password, key, agent (Windows OpenSSH) or pageant
	Password        string `json:"password"`        // auth password; secret
	KeyFile         string `json:"keyFile"`         // auth key: local absolute path
	Passphrase      string `json:"passphrase"`      // auth key: passphrase of the key file; secret, optional
	ApprovedHostKey string `json:"approvedHostKey"` // SHA256 fingerprint of an unknown host key the user approved
	KeepAlive       int    `json:"keepAlive"`       // seconds; 0 = 30
	LogFile         string `json:"logFile"`
}

const (
	sshDefaultPort      = 22
	sshDefaultKeepAlive = 30
	sshDialTimeout      = 15 * time.Second
	sshCheckTimeout     = 10 * time.Second
	sshAgentPipe        = `\\.\pipe\openssh-ssh-agent`
)

// Replaceable in tests.
var (
	sshKnownHostsPath = defaultKnownHostsPath
	sshAgentDial      = func() (io.ReadWriteCloser, error) { return os.OpenFile(sshAgentPipe, os.O_RDWR, 0) }
)

func defaultKnownHostsPath() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("de gebruikersmap is niet gevonden: %v", err)
	}
	return filepath.Join(home, ".ssh", "known_hosts"), nil
}

type sshNode struct {
	cfg    sshConfig
	addr   string // host:port of the jump host
	logf   func(string, ...any)
	closer func()
	ctx    context.Context
	cancel context.CancelFunc

	mu       sync.Mutex
	client   *ssh.Client
	signer   ssh.Signer // auth key: parsed once at up, kept for reconnects
	lastErr  string
	started  bool
	running  bool
	closed   bool
	resolved map[string]resolvedTarget
	forwards map[int]*Forwarder
	dialSem  chan struct{} // one (re)connect at a time; a channel, so that waiting for it can be cancelled
}

// sshHostKeyInfo: what TsSshProbeHostKey reports.
type sshHostKeyInfo struct {
	Status      string `json:"status"` // known, unknown, changed, error
	Fingerprint string `json:"fingerprint"`
	KeyType     string `json:"keyType"`
	Error       string `json:"error"`
}

// validSSHHost: a host name or an IP address; nothing ssh could take as an option or a second host. A single colon
// would be host:port.
func validSSHHost(host string) bool {
	if host == "" || len(host) > 253 || strings.HasPrefix(host, "-") || strings.Count(host, ":") == 1 {
		return false
	}
	for _, r := range host {
		ok := r == '.' || r == '-' || r == '_' || r == ':' || (r >= '0' && r <= '9') || (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z')
		if !ok {
			return false
		}
	}
	return true
}

func validSSHUser(user string) bool {
	if user == "" || len(user) > 256 || strings.HasPrefix(user, "-") {
		return false
	}
	for _, r := range user {
		if r < 0x20 || r == 0x7f || r == '@' || r == ' ' || r == '"' || r == '\'' {
			return false
		}
	}
	return true
}

// validKeyFile: a local absolute path (drive letter), never UNC or a device path.
func validKeyFile(path string) bool {
	if len(path) < 4 || strings.HasPrefix(path, `\\`) || strings.HasPrefix(path, "//") {
		return false
	}
	c := path[0] | 0x20
	if c < 'a' || c > 'z' || path[1] != ':' || (path[2] != '\\' && path[2] != '/') {
		return false
	}
	return !strings.ContainsAny(path, "\x00\r\n")
}

func parseSSHConfig(configJSON string) (sshConfig, error) {
	var cfg sshConfig
	if err := json.Unmarshal([]byte(configJSON), &cfg); err != nil {
		return cfg, fmt.Errorf("ongeldige configuratie: %v", err)
	}
	cfg.Host = strings.Trim(strings.TrimSpace(cfg.Host), "[]")
	if !validSSHHost(cfg.Host) {
		return cfg, fmt.Errorf("ongeldige jumphost %q", cfg.Host)
	}
	if cfg.Port == 0 {
		cfg.Port = sshDefaultPort
	}
	if cfg.Port < 1 || cfg.Port > 65535 {
		return cfg, fmt.Errorf("ongeldige poort %d", cfg.Port)
	}
	if !validSSHUser(cfg.User) {
		return cfg, errors.New("geen geldige gebruikersnaam voor de jumphost")
	}
	switch cfg.Auth {
	case "password":
		if cfg.Password == "" {
			return cfg, errors.New("geen wachtwoord voor de jumphost")
		}
	case "key":
		if !validKeyFile(cfg.KeyFile) {
			return cfg, errors.New("het sleutelbestand moet een lokaal, volledig pad zijn (geen netwerkpad)")
		}
	case "agent", "pageant":
	default:
		return cfg, fmt.Errorf("onbekende aanmeldmethode %q", cfg.Auth)
	}
	if cfg.ApprovedHostKey != "" && !strings.HasPrefix(cfg.ApprovedHostKey, "SHA256:") {
		return cfg, errors.New("ongeldige vingerafdruk van de hostsleutel")
	}
	if cfg.KeepAlive <= 0 {
		cfg.KeepAlive = sshDefaultKeepAlive
	}
	if cfg.KeepAlive > 3600 {
		cfg.KeepAlive = 3600
	}
	return cfg, nil
}

func newSSHNode(configJSON string) (*sshNode, error) {
	cfg, err := parseSSHConfig(configJSON)
	if err != nil {
		return nil, err
	}
	logf, closer := makeLogger(cfg.LogFile, newRedactor(cfg.Password, cfg.Passphrase))
	ctx, cancel := context.WithCancel(context.Background())
	return &sshNode{cfg: cfg, addr: net.JoinHostPort(cfg.Host, strconv.Itoa(cfg.Port)), logf: logf, closer: closer,
		ctx: ctx, cancel: cancel, forwards: map[int]*Forwarder{},
		dialSem: make(chan struct{}, 1)}, nil
}

// --- Host keys -----------------------------------------------------------------------------------------------------

// hostKeyAlgorithms: the algorithms that produce keys of these types (for HostKeyAlgorithms in the client config).
func hostKeyAlgorithms(types []string) []string {
	var algos []string
	seen := map[string]bool{}
	add := func(a string) {
		if !seen[a] {
			seen[a] = true
			algos = append(algos, a)
		}
	}
	for _, t := range types {
		switch t {
		case ssh.KeyAlgoRSA:
			add(ssh.KeyAlgoRSASHA512)
			add(ssh.KeyAlgoRSASHA256)
			add(ssh.KeyAlgoRSA)
		default:
			add(t)
		}
	}
	return algos
}

// hostKeyVerdict compares the offered key with known_hosts: known, unknown, or changed. A server that offers another
// key type than the one(s) in known_hosts is not "changed": the caller retries with the known types (wantTypes).
func hostKeyVerdict(khPath, addr string, remote net.Addr, key ssh.PublicKey) (verdict string, wantTypes []string, err error) {
	if _, statErr := os.Stat(khPath); errors.Is(statErr, os.ErrNotExist) {
		return "unknown", nil, nil
	}
	cb, err := knownhosts.New(khPath)
	if err != nil {
		return "", nil, fmt.Errorf("known_hosts kon niet worden gelezen: %v", err)
	}
	err = cb(addr, remote, key)
	if err == nil {
		return "known", nil, nil
	}
	var revoked *knownhosts.RevokedError
	if errors.As(err, &revoked) {
		return "changed", nil, nil
	}
	var keyErr *knownhosts.KeyError
	if !errors.As(err, &keyErr) {
		return "", nil, err
	}
	if len(keyErr.Want) == 0 {
		return "unknown", nil, nil
	}
	for _, w := range keyErr.Want {
		if w.Key.Type() == key.Type() {
			return "changed", nil, nil // same type, other key
		}
		wantTypes = append(wantTypes, w.Key.Type())
	}
	return "othertype", wantTypes, nil
}

func appendKnownHost(khPath, addr string, key ssh.PublicKey) error {
	if err := os.MkdirAll(filepath.Dir(khPath), 0o700); err != nil {
		return err
	}
	f, err := os.OpenFile(khPath, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()
	// Start on a new line when the file does not end with one.
	if st, err := f.Stat(); err == nil && st.Size() > 0 {
		if data, err := os.ReadFile(khPath); err == nil && !bytes.HasSuffix(data, []byte("\n")) {
			f.WriteString("\n")
		}
	}
	_, err = f.WriteString(knownhosts.Line([]string{knownhosts.Normalize(addr)}, key) + "\n")
	return err
}

// errHostKeyChanged / errHostKeyUnknown: refused by the host key check.
var (
	errHostKeyUnknown = errors.New("host key unknown")
	errHostKeyChanged = errors.New("host key changed")
)

// hostKeyCheck is the HostKeyCallback for a connection: known, or unknown and approved by fingerprint. It records
// what it saw in seen, and a "othertype" verdict in wantTypes for a retry.
type hostKeyCheck struct {
	khPath    string
	addr      string
	approved  string
	seen      ssh.PublicKey
	verdict   string
	wantTypes []string
}

func (h *hostKeyCheck) callback(_ string, remote net.Addr, key ssh.PublicKey) error {
	h.seen = key
	verdict, want, err := hostKeyVerdict(h.khPath, h.addr, remote, key)
	if err != nil {
		return err
	}
	h.verdict, h.wantTypes = verdict, want
	switch verdict {
	case "known":
		return nil
	case "unknown":
		if h.approved != "" && h.approved == ssh.FingerprintSHA256(key) {
			return nil
		}
		return errHostKeyUnknown
	case "othertype":
		return errHostKeyUnknown
	default:
		return errHostKeyChanged
	}
}

// probeHostKey connects to the jump host just far enough to see its host key (no authentication).
func probeHostKey(ctx context.Context, cfg sshConfig) sshHostKeyInfo {
	khPath, err := sshKnownHostsPath()
	if err != nil {
		return sshHostKeyInfo{Status: "error", Error: err.Error()}
	}
	addr := net.JoinHostPort(cfg.Host, strconv.Itoa(cfg.Port))
	var algos []string
	for attempt := 0; attempt < 2; attempt++ {
		check := &hostKeyCheck{khPath: khPath, addr: addr}
		conf := &ssh.ClientConfig{User: cfg.User, HostKeyCallback: check.callback, HostKeyAlgorithms: algos, Timeout: sshDialTimeout}
		conn, err := dialContext(ctx, addr)
		if err != nil {
			return sshHostKeyInfo{Status: "error", Error: fmt.Sprintf("de jumphost %s is niet bereikbaar: %v", addr, err)}
		}
		// ClientConfig.Timeout only applies to ssh.Dial: bound the handshake here, and honour cancellation.
		conn.SetDeadline(time.Now().Add(sshDialTimeout))
		stop := context.AfterFunc(ctx, func() { conn.Close() })
		c, chans, reqs, hsErr := ssh.NewClientConn(conn, addr, conf)
		stop()
		if hsErr == nil {
			// Known key and the server let us in without authentication: close at once.
			go ssh.DiscardRequests(reqs)
			go func() {
				for ch := range chans {
					ch.Reject(ssh.Prohibited, "")
				}
			}()
			c.Close()
		}
		conn.Close()
		if check.seen == nil {
			return sshHostKeyInfo{Status: "error", Error: fmt.Sprintf("geen SSH-server op %s: %v", addr, hsErr)}
		}
		if check.verdict == "othertype" && attempt == 0 {
			algos = hostKeyAlgorithms(check.wantTypes)
			continue
		}
		info := sshHostKeyInfo{Fingerprint: ssh.FingerprintSHA256(check.seen), KeyType: check.seen.Type()}
		switch check.verdict {
		case "known":
			info.Status = "known"
		case "unknown", "othertype":
			info.Status = "unknown"
		case "changed":
			info.Status = "changed"
		default:
			info.Status = "error"
			if hsErr != nil {
				info.Error = hsErr.Error()
			}
		}
		return info
	}
	return sshHostKeyInfo{Status: "error", Error: "onverwachte fout bij het controleren van de hostsleutel"}
}

func dialContext(ctx context.Context, addr string) (net.Conn, error) {
	d := net.Dialer{Timeout: sshDialTimeout, KeepAlive: 30 * time.Second}
	return d.DialContext(ctx, "tcp", addr)
}

// --- Authentication ------------------------------------------------------------------------------------------------

func (n *sshNode) loadSigner() (ssh.Signer, error) {
	data, err := os.ReadFile(n.cfg.KeyFile)
	if err != nil {
		return nil, fmt.Errorf("het sleutelbestand kon niet worden gelezen: %v", err)
	}
	defer clear(data)
	if isPPK(data) {
		signer, err := parsePPK(data, []byte(n.cfg.Passphrase))
		if errors.Is(err, errPPKPassphrase) {
			return nil, errors.New("het sleutelbestand is beveiligd met een wachtwoordzin: zet bij de jumphost \"Sleutel heeft een wachtwoordzin\" aan")
		}
		if err != nil {
			return nil, fmt.Errorf("de PuTTY-sleutel kon niet worden geopend: %v", err)
		}
		return signer, nil
	}
	signer, err := ssh.ParsePrivateKey(data)
	var missing *ssh.PassphraseMissingError
	if errors.As(err, &missing) {
		if n.cfg.Passphrase == "" {
			return nil, errors.New("het sleutelbestand is beveiligd met een wachtwoordzin: zet bij de jumphost \"Sleutel heeft een wachtwoordzin\" aan")
		}
		signer, err = ssh.ParsePrivateKeyWithPassphrase(data, []byte(n.cfg.Passphrase))
		if err != nil {
			return nil, fmt.Errorf("het sleutelbestand kon niet worden geopend (verkeerde wachtwoordzin?): %v", err)
		}
	} else if err != nil {
		return nil, fmt.Errorf("het sleutelbestand is geen bruikbare private sleutel (OpenSSH-, PEM- of PuTTY-formaat): %v", err)
	}
	return signer, nil
}

// authMethods for the configured method. close: release resources after the handshake (agent pipe).
func (n *sshNode) authMethods() (methods []ssh.AuthMethod, closeFn func(), err error) {
	closeFn = func() {}
	switch n.cfg.Auth {
	case "password":
		pw := n.cfg.Password
		methods = []ssh.AuthMethod{
			ssh.Password(pw),
			// Many servers only offer keyboard-interactive: answer a single hidden prompt with the password.
			ssh.KeyboardInteractive(func(_, _ string, questions []string, echos []bool) ([]string, error) {
				if len(questions) == 0 {
					return nil, nil
				}
				if len(questions) == 1 && !echos[0] {
					return []string{pw}, nil
				}
				return nil, errors.New("de jumphost vraagt meer dan een wachtwoord (bijv. een tweede factor); dat wordt niet ondersteund")
			}),
		}
	case "key":
		n.mu.Lock()
		signer := n.signer
		n.mu.Unlock()
		if signer == nil {
			return nil, closeFn, errors.New("sleutel niet geladen")
		}
		methods = []ssh.AuthMethod{ssh.PublicKeys(signer)}
	case "agent":
		conn, err := sshAgentDial()
		if err != nil {
			return nil, closeFn, fmt.Errorf("de OpenSSH-agent is niet bereikbaar (draait de service \"OpenSSH Authentication Agent\" en staat de sleutel erin? ssh-add): %v", err)
		}
		methods = []ssh.AuthMethod{ssh.PublicKeysCallback(agent.NewClient(conn).Signers)}
		closeFn = func() { conn.Close() }
	case "pageant":
		conn, err := pageantDial()
		if err != nil {
			return nil, closeFn, err
		}
		methods = []ssh.AuthMethod{ssh.PublicKeysCallback(agent.NewClient(conn).Signers)}
		closeFn = func() { conn.Close() }
	}
	return methods, closeFn, nil
}

// --- Connection ----------------------------------------------------------------------------------------------------

// connect opens a new client connection to the jump host: host key check, then authentication.
func (n *sshNode) connect(ctx context.Context) (*ssh.Client, error) {
	khPath, err := sshKnownHostsPath()
	if err != nil {
		return nil, err
	}
	methods, closeAuth, err := n.authMethods()
	if err != nil {
		return nil, err
	}
	defer closeAuth()
	var algos []string
	for attempt := 0; attempt < 2; attempt++ {
		check := &hostKeyCheck{khPath: khPath, addr: n.addr, approved: n.cfg.ApprovedHostKey}
		conf := &ssh.ClientConfig{User: n.cfg.User, Auth: methods, HostKeyCallback: check.callback, HostKeyAlgorithms: algos, Timeout: sshDialTimeout}
		conn, err := dialContext(ctx, n.addr)
		if err != nil {
			return nil, fmt.Errorf("de jumphost %s is niet bereikbaar: %v", n.addr, err)
		}
		// Honour cancellation (Close) during the handshake, and bound it (ClientConfig.Timeout only covers ssh.Dial).
		conn.SetDeadline(time.Now().Add(sshDialTimeout))
		stop := context.AfterFunc(ctx, func() { conn.Close() })
		c, chans, reqs, err := ssh.NewClientConn(conn, n.addr, conf)
		stop()
		if err == nil {
			conn.SetDeadline(time.Time{})
			if check.verdict == "unknown" {
				// The user approved this key: remember it like ssh does.
				if werr := appendKnownHost(khPath, n.addr, check.seen); werr != nil {
					n.logf("known_hosts niet bijgewerkt: %v", werr)
				} else {
					n.logf("hostsleutel %s van %s toegevoegd aan known_hosts", ssh.FingerprintSHA256(check.seen), n.addr)
				}
			}
			return ssh.NewClient(c, chans, reqs), nil
		}
		conn.Close()
		if ctx.Err() != nil {
			return nil, errClosed
		}
		switch {
		case check.verdict == "othertype" && attempt == 0:
			algos = hostKeyAlgorithms(check.wantTypes)
			continue
		case errors.Is(err, errHostKeyChanged):
			return nil, fmt.Errorf("de hostsleutel van %s is GEWIJZIGD (%s) en past niet bij known_hosts: mogelijk een aanval. Klopt de wijziging, verwijder dan de oude regel uit %s", n.addr, ssh.FingerprintSHA256(check.seen), khPath)
		case errors.Is(err, errHostKeyUnknown):
			return nil, fmt.Errorf("de hostsleutel van %s (%s) is onbekend en niet goedgekeurd", n.addr, fingerprintOf(check.seen))
		case strings.Contains(err.Error(), "unable to authenticate"):
			return nil, fmt.Errorf("aanmelden bij de jumphost %s als %s geweigerd: controleer gebruikersnaam, wachtwoord of sleutel", n.addr, n.cfg.User)
		default:
			return nil, fmt.Errorf("SSH-verbinding met %s mislukt: %v", n.addr, err)
		}
	}
	return nil, errors.New("onverwachte fout bij het verbinden met de jumphost")
}

func fingerprintOf(key ssh.PublicKey) string {
	if key == nil {
		return "?"
	}
	return ssh.FingerprintSHA256(key)
}

func (n *sshNode) setErr(err error) {
	n.mu.Lock()
	if err == nil {
		n.lastErr = ""
	} else {
		n.lastErr = err.Error()
	}
	n.mu.Unlock()
}

func (n *sshNode) lastError() string {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.lastErr
}

// up connects and logs on to the jump host.
func (n *sshNode) up(timeout time.Duration) error {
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

func (n *sshNode) start(timeout time.Duration) error {
	if n.cfg.Auth == "key" {
		signer, err := n.loadSigner()
		if err != nil {
			return err
		}
		n.mu.Lock()
		n.signer = signer
		n.mu.Unlock()
	}
	ctx, cancel := context.WithTimeout(n.ctx, timeout)
	defer cancel()
	c, err := n.connect(ctx)
	if err != nil {
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			return errTimeout
		}
		return err
	}
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		c.Close()
		return errClosed
	}
	n.client = c
	n.running = true
	n.mu.Unlock()
	n.logf("aangemeld bij jumphost %s als %s", n.addr, n.cfg.User)
	go n.keepAlive(c)
	return nil
}

// keepAlive pings the jump host; when it stops answering the client is dropped and the next dial reconnects.
func (n *sshNode) keepAlive(c *ssh.Client) {
	t := time.NewTicker(time.Duration(n.cfg.KeepAlive) * time.Second)
	defer t.Stop()
	for {
		select {
		case <-n.ctx.Done():
			return
		case <-t.C:
		}
		res := make(chan error, 1)
		go func() {
			_, _, err := c.SendRequest("keepalive@openssh.com", true, nil)
			res <- err
		}()
		var err error
		select {
		case err = <-res:
		case <-time.After(15 * time.Second):
			err = errors.New("geen antwoord")
		case <-n.ctx.Done():
			return
		}
		if err != nil {
			n.logf("jumphost %s antwoordt niet meer: %v", n.addr, err)
			n.dropClient(c)
			return
		}
	}
}

func (n *sshNode) dropClient(c *ssh.Client) {
	n.mu.Lock()
	if n.client == c {
		n.client = nil
	}
	n.mu.Unlock()
	c.Close()
}

// currentClient: the live connection, reconnecting (with the same host key rules) when it was lost.
func (n *sshNode) currentClient(ctx context.Context) (*ssh.Client, error) {
	n.mu.Lock()
	c, closed, running := n.client, n.closed, n.running
	n.mu.Unlock()
	if closed {
		return nil, errClosed
	}
	if c != nil {
		return c, nil
	}
	if !running {
		return nil, errOffline{msg: "niet aangemeld bij de jumphost"}
	}
	select {
	case n.dialSem <- struct{}{}:
		defer func() { <-n.dialSem }()
	case <-ctx.Done():
		return nil, ctx.Err()
	case <-n.ctx.Done():
		return nil, errClosed
	}
	n.mu.Lock()
	c = n.client
	n.mu.Unlock()
	if c != nil {
		return c, nil
	}
	n.logf("opnieuw verbinden met jumphost %s", n.addr)
	merged, cancel := context.WithCancel(ctx)
	defer cancel()
	stop := context.AfterFunc(n.ctx, cancel)
	defer stop()
	c, err := n.connect(merged)
	if err != nil {
		return nil, errOffline{msg: err.Error()}
	}
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		c.Close()
		return nil, errClosed
	}
	n.client = c
	n.mu.Unlock()
	go n.keepAlive(c)
	return c, nil
}

func (n *sshNode) status() nodeStatus {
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
	return st
}

// splitTarget: host:port with a valid host and port. The jump host resolves the name (its own network).
func splitTarget(address string) (string, string, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return "", "", fmt.Errorf("ongeldig doel %q", address)
	}
	host = strings.Trim(host, "[]")
	if !validSSHHost(host) {
		return "", "", fmt.Errorf("ongeldig doel %q", address)
	}
	if p, err := strconv.Atoi(port); err != nil || p < 1 || p > 65535 {
		return "", "", fmt.Errorf("ongeldige poort in doel %q", address)
	}
	return host, port, nil
}

func (n *sshNode) dialTarget(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := splitTarget(address)
	if err != nil {
		return nil, err
	}
	c, err := n.currentClient(ctx)
	if err != nil {
		return nil, err
	}
	type result struct {
		conn net.Conn
		err  error
	}
	res := make(chan result, 1)
	go func() {
		conn, err := c.Dial(network, net.JoinHostPort(host, port))
		res <- result{conn, err}
	}()
	select {
	case r := <-res:
		if r.err != nil {
			return nil, fmt.Errorf("de jumphost kan %s niet bereiken: %v", address, r.err)
		}
		return r.conn, nil
	case <-ctx.Done():
		go func() {
			if r := <-res; r.conn != nil {
				r.conn.Close()
			}
		}()
		return nil, fmt.Errorf("de jumphost kon %s niet op tijd bereiken", address)
	}
}

// checkTarget: the jump host is connected and can open a channel to the target (opened and closed at once).
func (n *sshNode) checkTarget(address string) error {
	host, _, err := splitTarget(address)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(n.ctx, sshCheckTimeout)
	defer cancel()
	conn, err := n.dialTarget(ctx, "tcp", address)
	if err != nil {
		var off errOffline
		if errors.As(err, &off) {
			return err
		}
		return errOffline{msg: err.Error()}
	}
	conn.Close()
	n.mu.Lock()
	if n.resolved == nil || len(n.resolved) >= maxResolved {
		n.resolved = map[string]resolvedTarget{}
	}
	n.resolved[address] = resolvedTarget{Name: host}
	n.mu.Unlock()
	return nil
}

func (n *sshNode) lastResolved(address string) resolvedTarget {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.resolved[address]
}

func (n *sshNode) addForward(localAddr, target string) (int, error) {
	if _, _, err := splitTarget(target); err != nil {
		return 0, err
	}
	n.mu.Lock()
	closed := n.closed
	n.mu.Unlock()
	if closed {
		return 0, errClosed
	}
	f, err := StartForwarder(localAddr, target, uint32(os.Getpid()), n.dialTarget, n.logf)
	if err != nil {
		return 0, err
	}
	n.mu.Lock()
	n.forwards[f.Port()] = f
	n.mu.Unlock()
	n.logf("forward %s:%d -> %s via %s", localAddr, f.Port(), target, n.addr)
	return f.Port(), nil
}

func (n *sshNode) forward(port int) *Forwarder {
	n.mu.Lock()
	defer n.mu.Unlock()
	return n.forwards[port]
}

func (n *sshNode) removeForward(port int) error {
	n.mu.Lock()
	f, ok := n.forwards[port]
	delete(n.forwards, port)
	n.mu.Unlock()
	if !ok {
		return errNotFound
	}
	return f.Close()
}

func (n *sshNode) close() {
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		return
	}
	n.closed = true
	fwds := n.forwards
	n.forwards = map[int]*Forwarder{}
	c := n.client
	n.client = nil
	n.signer = nil
	n.mu.Unlock()

	n.cancel()
	for _, f := range fwds {
		f.Close()
	}
	if c != nil {
		c.Close()
	}
	n.closer()
}

// sshProbe is TsSshProbeHostKey: the host key of the jump host in configJSON (only host, port and user are used).
func sshProbe(configJSON string) sshHostKeyInfo {
	var cfg sshConfig
	if err := json.Unmarshal([]byte(configJSON), &cfg); err != nil {
		return sshHostKeyInfo{Status: "error", Error: "ongeldige configuratie"}
	}
	cfg.Host = strings.Trim(strings.TrimSpace(cfg.Host), "[]")
	if !validSSHHost(cfg.Host) {
		return sshHostKeyInfo{Status: "error", Error: fmt.Sprintf("ongeldige jumphost %q", cfg.Host)}
	}
	if cfg.Port == 0 {
		cfg.Port = sshDefaultPort
	}
	if cfg.Port < 1 || cfg.Port > 65535 {
		return sshHostKeyInfo{Status: "error", Error: "ongeldige poort"}
	}
	if !validSSHUser(cfg.User) {
		cfg.User = "probe"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*sshDialTimeout)
	defer cancel()
	return probeHostKey(ctx, cfg)
}
