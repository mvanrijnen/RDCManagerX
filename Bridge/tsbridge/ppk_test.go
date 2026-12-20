package main

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/hmac"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha1"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"hash"
	"io"
	"math/big"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/crypto/argon2"
	"golang.org/x/crypto/ssh"
	"golang.org/x/crypto/ssh/agent"
)

// --- A .ppk writer following the format description, for the tests --------------------------------------------------

func sshString(b []byte) []byte {
	out := make([]byte, 4, 4+len(b))
	binary.BigEndian.PutUint32(out, uint32(len(b)))
	return append(out, b...)
}

func sshMpint(n *big.Int) []byte {
	b := n.Bytes()
	if len(b) > 0 && b[0]&0x80 != 0 {
		b = append([]byte{0}, b...)
	}
	return sshString(b)
}

func ppkBlobs(t *testing.T, key any) (algo string, public, private []byte) {
	t.Helper()
	switch k := key.(type) {
	case ed25519.PrivateKey:
		algo = "ssh-ed25519"
		public = append(sshString([]byte(algo)), sshString(k.Public().(ed25519.PublicKey))...)
		// Like PuTTY: the seed as a minimal little-endian unsigned integer (trailing zero bytes dropped).
		private = sshString(bytes.TrimRight(k.Seed(), "\x00"))
	case *rsa.PrivateKey:
		algo = "ssh-rsa"
		public = append(append(sshString([]byte(algo)), sshMpint(big.NewInt(int64(k.E)))...), sshMpint(k.N)...)
		private = append(append(append(sshMpint(k.D), sshMpint(k.Primes[0])...), sshMpint(k.Primes[1])...), sshMpint(k.Precomputed.Qinv)...)
	case *ecdsa.PrivateKey:
		curve := map[elliptic.Curve]string{elliptic.P256(): "nistp256", elliptic.P384(): "nistp384", elliptic.P521(): "nistp521"}[k.Curve]
		algo = "ecdsa-sha2-" + curve
		ek, err := k.ECDH()
		if err != nil {
			t.Fatal(err)
		}
		public = append(append(sshString([]byte(algo)), sshString([]byte(curve))...), sshString(ek.PublicKey().Bytes())...)
		private = sshMpint(new(big.Int).SetBytes(ek.Bytes()))
	default:
		t.Fatalf("unsupported key %T", key)
	}
	return
}

func base64Lines(b []byte) (int, string) {
	s := base64.StdEncoding.EncodeToString(b)
	var lines []string
	for len(s) > 64 {
		lines = append(lines, s[:64])
		s = s[64:]
	}
	lines = append(lines, s)
	return len(lines), strings.Join(lines, "\n")
}

// writePPK: version 2 or 3; empty passphrase = not encrypted; kdf only for version 3 ("Argon2id", "Argon2i", "Argon2d").
func writePPK(t *testing.T, key any, version int, passphrase, kdf string) []byte {
	t.Helper()
	algo, public, private := ppkBlobs(t, key)
	encryption := "none"
	if passphrase != "" {
		encryption = "aes256-cbc"
		if pad := len(private) % aes.BlockSize; pad != 0 {
			private = append(private, make([]byte, aes.BlockSize-pad)...)
		}
	}
	comment := "test key"
	var aesKey, iv, macKey []byte
	salt := []byte("0123456789abcdef")
	if version == 2 {
		mh := sha1.New()
		mh.Write([]byte("putty-private-key-file-mac-key"))
		mh.Write([]byte(passphrase))
		macKey = mh.Sum(nil)
		if passphrase != "" {
			h0 := sha1.Sum(append([]byte{0, 0, 0, 0}, passphrase...))
			h1 := sha1.Sum(append([]byte{0, 0, 0, 1}, passphrase...))
			aesKey = append(h0[:], h1[:]...)[:32]
			iv = make([]byte, 16)
		}
	} else if passphrase != "" {
		var out []byte
		if kdf == "Argon2i" {
			out = argon2.Key([]byte(passphrase), salt, 2, 64, 1, 80)
		} else {
			out = argon2.IDKey([]byte(passphrase), salt, 2, 64, 1, 80)
		}
		aesKey, iv, macKey = out[:32], out[32:48], out[48:]
	} else {
		macKey = []byte{}
	}
	var mac hash.Hash
	if version == 2 {
		mac = hmac.New(sha1.New, macKey)
	} else {
		mac = hmac.New(sha256.New, macKey)
	}
	for _, f := range [][]byte{[]byte(algo), []byte(encryption), []byte(comment), public, private} {
		mac.Write(sshString(f))
	}
	sum := mac.Sum(nil)
	if passphrase != "" {
		block, _ := aes.NewCipher(aesKey)
		cipher.NewCBCEncrypter(block, iv).CryptBlocks(private, private)
	}
	var b strings.Builder
	fmt.Fprintf(&b, "PuTTY-User-Key-File-%d: %s\r\nEncryption: %s\r\nComment: %s\r\n", version, algo, encryption, comment)
	n, lines := base64Lines(public)
	fmt.Fprintf(&b, "Public-Lines: %d\r\n%s\r\n", n, strings.ReplaceAll(lines, "\n", "\r\n"))
	if version == 3 && passphrase != "" {
		fmt.Fprintf(&b, "Key-Derivation: %s\r\nArgon2-Memory: 64\r\nArgon2-Passes: 2\r\nArgon2-Parallelism: 1\r\nArgon2-Salt: %s\r\n", kdf, hex.EncodeToString(salt))
	}
	n, lines = base64Lines(private)
	fmt.Fprintf(&b, "Private-Lines: %d\r\n%s\r\n", n, strings.ReplaceAll(lines, "\n", "\r\n"))
	fmt.Fprintf(&b, "Private-MAC: %s\r\n", hex.EncodeToString(sum))
	return []byte(b.String())
}

func testKeys(t *testing.T) map[string]any {
	t.Helper()
	_, ed, _ := ed25519.GenerateKey(rand.Reader)
	rk, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	// A seed ending in zero bytes: PuTTY stores it shorter than 32 bytes.
	seed := make([]byte, ed25519.SeedSize)
	rand.Read(seed[:ed25519.SeedSize-2])
	keys := map[string]any{"ed25519": ed, "ed25519-short": ed25519.NewKeyFromSeed(seed), "rsa": rk}
	for name, c := range map[string]elliptic.Curve{"p256": elliptic.P256(), "p384": elliptic.P384(), "p521": elliptic.P521()} {
		k, err := ecdsa.GenerateKey(c, rand.Reader)
		if err != nil {
			t.Fatal(err)
		}
		keys[name] = k
	}
	return keys
}

func samePublicKey(t *testing.T, signer ssh.Signer, key any) {
	t.Helper()
	want, err := ssh.NewSignerFromKey(key)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(signer.PublicKey().Marshal(), want.PublicKey().Marshal()) {
		t.Fatal("public key differs")
	}
	sig, err := signer.Sign(rand.Reader, []byte("data"))
	if err != nil {
		t.Fatal(err)
	}
	if err := want.PublicKey().Verify([]byte("data"), sig); err != nil {
		t.Fatalf("signature does not verify: %v", err)
	}
}

func TestPPKAllTypesAndVersions(t *testing.T) {
	pass := "not" + "-a-real-" + "passphrase"
	for name, key := range testKeys(t) {
		for _, c := range []struct {
			version    int
			passphrase string
			kdf        string
		}{{2, "", ""}, {2, pass, ""}, {3, "", ""}, {3, pass, "Argon2id"}, {3, pass, "Argon2i"}} {
			label := fmt.Sprintf("%s v%d enc=%v %s", name, c.version, c.passphrase != "", c.kdf)
			data := writePPK(t, key, c.version, c.passphrase, c.kdf)
			if !isPPK(data) {
				t.Fatalf("%s: not detected as ppk", label)
			}
			signer, err := parsePPK(data, []byte(c.passphrase))
			if err != nil {
				t.Fatalf("%s: %v", label, err)
			}
			samePublicKey(t, signer, key)
			if c.passphrase != "" {
				if _, err := parsePPK(data, nil); !errors.Is(err, errPPKPassphrase) {
					t.Fatalf("%s: no passphrase: %v", label, err)
				}
				if _, err := parsePPK(data, []byte("wrong")); err == nil || !strings.Contains(err.Error(), "wrong passphrase") {
					t.Fatalf("%s: wrong passphrase accepted: %v", label, err)
				}
			}
		}
	}
}

func TestPPKRefusesTamperingAndUnsupported(t *testing.T) {
	_, ed, _ := ed25519.GenerateKey(rand.Reader)
	data := writePPK(t, ed, 3, "", "")
	tampered := bytes.Replace(data, []byte("Comment: test key"), []byte("Comment: evil key"), 1)
	if _, err := parsePPK(tampered, nil); err == nil || !strings.Contains(err.Error(), "MAC") {
		t.Fatalf("tampered file accepted: %v", err)
	}
	argon2d := writePPK(t, ed, 3, "pw", "Argon2id")
	argon2d = bytes.Replace(argon2d, []byte("Argon2id"), []byte("Argon2d"), 1)
	if _, err := parsePPK(argon2d, []byte("pw")); err == nil || !strings.Contains(err.Error(), "Argon2d") {
		t.Fatalf("Argon2d: %v", err)
	}
	dsa := []byte("PuTTY-User-Key-File-3: ssh-dss\r\nEncryption: none\r\nComment: x\r\nPublic-Lines: 1\r\n" +
		base64.StdEncoding.EncodeToString(sshString([]byte("ssh-dss"))) + "\r\nPrivate-Lines: 0\r\n\r\nPrivate-MAC: 00\r\n")
	if _, err := parsePPK(dsa, nil); err == nil {
		t.Fatal("DSA accepted")
	}
	for _, bad := range []string{"", "PuTTY-User-Key-File-1: ssh-rsa\r\n", "PuTTY-User-Key-File-3: ssh-ed25519\r\nEncryption: none\r\n", "PuTTY-User-Key-File-3: ssh-ed25519\r\nPublic-Lines: 99999\r\n"} {
		if _, err := parsePPK([]byte(bad), nil); err == nil {
			t.Fatalf("accepted %q", bad)
		}
	}
}

func TestSSHPPKKeyFileAndPageantAuth(t *testing.T) {
	host := newHostSigner(t)
	srv := startTestSSHServer(t, host)
	echo := startEcho(t)
	useKnownHosts(t, knownLine(srv.port(), host.PublicKey()))
	_, ed, _ := ed25519.GenerateKey(rand.Reader)
	pub, _ := ssh.NewPublicKey(ed.Public())
	srv.authorized = pub
	keyFile := filepath.Join(t.TempDir(), "key.ppk")
	if err := os.WriteFile(keyFile, writePPK(t, ed, 3, "pp", "Argon2id"), 0o600); err != nil {
		t.Fatal(err)
	}
	n, err := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "gina", "auth": "key", "keyFile": keyFile, "passphrase": "pp"}))
	if err != nil {
		t.Fatal(err)
	}
	defer n.close()
	if err := n.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	echoThrough(t, n, echo)

	// Without the passphrase: a clear message.
	n3, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "gina", "auth": "key", "keyFile": keyFile}))
	defer n3.close()
	if err := n3.up(10 * time.Second); err == nil || !strings.Contains(err.Error(), "wachtwoordzin") {
		t.Fatalf("missing passphrase: %v", err)
	}

	// Pageant: an agent with the key, reached through the test hook.
	keyring := agent.NewKeyring()
	if err := keyring.Add(agent.AddedKey{PrivateKey: ed}); err != nil {
		t.Fatal(err)
	}
	old := pageantDial
	pageantDial = func() (io.ReadWriteCloser, error) {
		a, b := net.Pipe()
		go agent.ServeAgent(keyring, b)
		return a, nil
	}
	t.Cleanup(func() { pageantDial = old })
	n2, _ := newSSHNode(sshConfigJSON(t, map[string]any{"host": "127.0.0.1", "port": srv.port(), "user": "gina", "auth": "pageant"}))
	defer n2.close()
	if err := n2.up(10 * time.Second); err != nil {
		t.Fatal(err)
	}
	echoThrough(t, n2, echo)
}

func TestPageantPipePattern(t *testing.T) {
	good := "pageant.jan." + strings.Repeat("ab", 32)
	for _, c := range []struct {
		name string
		ok   bool
	}{{good, true}, {"pageant.jan.xyz", false}, {"openssh-ssh-agent", false}, {"pageant.a\\b." + strings.Repeat("ab", 32), false}} {
		if pageantPipePattern.MatchString(c.name) != c.ok {
			t.Fatalf("%q: want %v", c.name, c.ok)
		}
	}
	old := pageantList
	defer func() { pageantList = old }()
	pageantList = func() ([]string, error) { return []string{"openssh-ssh-agent", "other"}, nil }
	if _, err := pageantPipeForSsh(); err == nil || !strings.Contains(err.Error(), "niet gevonden") {
		t.Fatalf("no pageant: %v", err)
	}
}

// TestRealPageant loads an unencrypted .ppk into the real pageant.exe and reads it back through the pipe search.
// Only with RDCMX_PAGEANT_TEST=1 and when Pageant is not running yet (it would otherwise add the key to the user's
// own Pageant).
func TestRealPageant(t *testing.T) {
	if os.Getenv("RDCMX_PAGEANT_TEST") != "1" {
		t.Skip("set RDCMX_PAGEANT_TEST=1")
	}
	exe := `C:\Program Files\PuTTY\pageant.exe`
	if _, err := os.Stat(exe); err != nil {
		t.Skip("pageant.exe not installed")
	}
	if _, _, err := findPageant(); err == nil {
		t.Skip("Pageant already runs")
	}
	_, ed, _ := ed25519.GenerateKey(rand.Reader)
	rk, _ := rsa.GenerateKey(rand.Reader, 2048)
	dir := t.TempDir()
	keyFile := filepath.Join(dir, "key3.ppk")
	keyFile2 := filepath.Join(dir, "key2.ppk")
	if err := os.WriteFile(keyFile, writePPK(t, ed, 3, "", ""), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(keyFile2, writePPK(t, rk, 2, "", ""), 0o600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(exe, keyFile, keyFile2)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() { cmd.Process.Kill(); cmd.Wait() }()
	var conn io.ReadWriteCloser
	var err error
	for i := 0; i < 50; i++ {
		if conn, _, err = findPageant(); err == nil {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	keys, err := agent.NewClient(conn).List()
	if err != nil {
		t.Fatal(err)
	}
	want, _ := ssh.NewSignerFromKey(ed)
	want2, _ := ssh.NewSignerFromKey(rk)
	found := map[string]bool{}
	for _, k := range keys {
		found[string(k.Marshal())] = true
	}
	if len(keys) != 2 || !found[string(want.PublicKey().Marshal())] || !found[string(want2.PublicKey().Marshal())] {
		t.Fatalf("pageant has %d keys, not ours", len(keys))
	}
	pipe, err := pageantPipeForSsh()
	if err != nil || !strings.HasPrefix(pipe, "//./pipe/pageant.") {
		t.Fatalf("pipe for ssh: %q %v", pipe, err)
	}
}
