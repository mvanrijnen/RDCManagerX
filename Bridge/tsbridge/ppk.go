package main

// PuTTY private key files (.ppk), versions 2 and 3, for the SSH jump host route (issue #54).
//
// Format (https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html):
//
//	PuTTY-User-Key-File-3: ssh-ed25519
//	Encryption: aes256-cbc | none
//	Comment: ...
//	Public-Lines: n      + base64 public blob
//	Key-Derivation: Argon2id|Argon2i  (v3, encrypted only; Argon2d is refused: not in x/crypto)
//	Argon2-Memory/Passes/Parallelism/Salt
//	Private-Lines: n     + base64 private blob (AES-256-CBC when encrypted)
//	Private-MAC: hex     HMAC (v2: SHA-1, v3: SHA-256) over algorithm, encryption, comment, public and private blob
//
// The MAC is always checked (also without encryption), so a tampered file is refused before a key is built from it.
// Supported key types: ssh-ed25519, ssh-rsa, ecdsa-sha2-nistp256/384/521. DSA is refused.

import (
	"bufio"
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/hmac"
	"crypto/rsa"
	"crypto/sha1"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"hash"
	"math/big"
	"strconv"
	"strings"

	"golang.org/x/crypto/argon2"
	"golang.org/x/crypto/ssh"
)

var errPPKPassphrase = errors.New("ppk: passphrase needed")

// isPPK: the file starts like a PuTTY key file.
func isPPK(data []byte) bool {
	return bytes.HasPrefix(data, []byte("PuTTY-User-Key-File-"))
}

type ppkFile struct {
	version    int
	algo       string
	encryption string
	comment    string
	public     []byte
	private    []byte
	kdf        string
	memory     uint32
	passes     uint32
	threads    uint8
	salt       []byte
	mac        []byte
}

func parsePPKText(data []byte) (*ppkFile, error) {
	f := &ppkFile{}
	sc := bufio.NewScanner(bytes.NewReader(data))
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	header := func() (string, string, error) {
		if !sc.Scan() {
			return "", "", errors.New("ppk: unexpected end of file")
		}
		line := strings.TrimRight(sc.Text(), "\r")
		k, v, ok := strings.Cut(line, ": ")
		if !ok {
			return "", "", fmt.Errorf("ppk: malformed line %q", line)
		}
		return k, v, nil
	}
	lines := func(n string) ([]byte, error) {
		count, err := strconv.Atoi(n)
		if err != nil || count < 0 || count > 1000 {
			return nil, errors.New("ppk: bad line count")
		}
		var b strings.Builder
		for i := 0; i < count; i++ {
			if !sc.Scan() {
				return nil, errors.New("ppk: unexpected end of file")
			}
			b.WriteString(strings.TrimSpace(sc.Text()))
		}
		return base64.StdEncoding.DecodeString(b.String())
	}
	k, v, err := header()
	if err != nil {
		return nil, err
	}
	switch k {
	case "PuTTY-User-Key-File-2":
		f.version = 2
	case "PuTTY-User-Key-File-3":
		f.version = 3
	default:
		return nil, fmt.Errorf("ppk: unsupported version %q", k)
	}
	f.algo = v
	for {
		k, v, err = header()
		if err != nil {
			return nil, err
		}
		switch k {
		case "Encryption":
			f.encryption = v
		case "Comment":
			f.comment = v
		case "Public-Lines":
			if f.public, err = lines(v); err != nil {
				return nil, err
			}
		case "Key-Derivation":
			f.kdf = v
		case "Argon2-Memory", "Argon2-Passes", "Argon2-Parallelism":
			n, err := strconv.ParseUint(v, 10, 32)
			if err != nil {
				return nil, fmt.Errorf("ppk: bad %s", k)
			}
			switch k {
			case "Argon2-Memory":
				f.memory = uint32(n)
			case "Argon2-Passes":
				f.passes = uint32(n)
			default:
				if n == 0 || n > 255 {
					return nil, errors.New("ppk: bad Argon2-Parallelism")
				}
				f.threads = uint8(n)
			}
		case "Argon2-Salt":
			if f.salt, err = hex.DecodeString(v); err != nil {
				return nil, errors.New("ppk: bad Argon2-Salt")
			}
		case "Private-Lines":
			if f.private, err = lines(v); err != nil {
				return nil, err
			}
		case "Private-MAC":
			if f.mac, err = hex.DecodeString(v); err != nil {
				return nil, errors.New("ppk: bad Private-MAC")
			}
			return f, nil
		default:
			return nil, fmt.Errorf("ppk: unexpected field %q", k)
		}
	}
}

// keys derives the AES key, IV and MAC key from the passphrase.
func (f *ppkFile) keys(passphrase []byte) (aesKey, iv, macKey []byte, err error) {
	encrypted := f.encryption == "aes256-cbc"
	if f.version == 2 {
		mh := sha1.New()
		mh.Write([]byte("putty-private-key-file-mac-key"))
		if encrypted {
			mh.Write(passphrase)
		}
		macKey = mh.Sum(nil)
		if encrypted {
			var k []byte
			for i := uint32(0); i < 2; i++ {
				h := sha1.New()
				var seq [4]byte
				binary.BigEndian.PutUint32(seq[:], i)
				h.Write(seq[:])
				h.Write(passphrase)
				k = h.Sum(k)
			}
			aesKey, iv = k[:32], make([]byte, aes.BlockSize)
		}
		return aesKey, iv, macKey, nil
	}
	if !encrypted {
		return nil, nil, []byte{}, nil
	}
	if f.memory == 0 || f.memory > 1024*1024 || f.passes == 0 || f.passes > 1000 || f.threads == 0 || len(f.salt) == 0 {
		return nil, nil, nil, errors.New("ppk: bad Argon2 parameters")
	}
	var out []byte
	switch f.kdf {
	case "Argon2id":
		out = argon2.IDKey(passphrase, f.salt, f.passes, f.memory, f.threads, 80)
	case "Argon2i":
		out = argon2.Key(passphrase, f.salt, f.passes, f.memory, f.threads, 80)
	default:
		return nil, nil, nil, fmt.Errorf("ppk: key derivation %q is not supported (save the key again with PuTTYgen using Argon2id)", f.kdf)
	}
	return out[:32], out[32:48], out[48:], nil
}

// parsePPK turns a .ppk file into a signer. errPPKPassphrase when the file is encrypted and no passphrase was given.
func parsePPK(data, passphrase []byte) (ssh.Signer, error) {
	f, err := parsePPKText(data)
	if err != nil {
		return nil, err
	}
	switch f.encryption {
	case "none":
	case "aes256-cbc":
		if len(passphrase) == 0 {
			return nil, errPPKPassphrase
		}
	default:
		return nil, fmt.Errorf("ppk: unsupported encryption %q", f.encryption)
	}
	aesKey, iv, macKey, err := f.keys(passphrase)
	if err != nil {
		return nil, err
	}
	priv := append([]byte(nil), f.private...)
	defer clear(priv)
	if f.encryption == "aes256-cbc" {
		if len(priv) == 0 || len(priv)%aes.BlockSize != 0 {
			return nil, errors.New("ppk: bad private blob length")
		}
		block, err := aes.NewCipher(aesKey)
		if err != nil {
			return nil, err
		}
		cipher.NewCBCDecrypter(block, iv).CryptBlocks(priv, priv)
	}
	var mac hash.Hash
	if f.version == 2 {
		mac = hmac.New(sha1.New, macKey)
	} else {
		mac = hmac.New(sha256.New, macKey)
	}
	for _, field := range [][]byte{[]byte(f.algo), []byte(f.encryption), []byte(f.comment), f.public, priv} {
		var l [4]byte
		binary.BigEndian.PutUint32(l[:], uint32(len(field)))
		mac.Write(l[:])
		mac.Write(field)
	}
	if subtle.ConstantTimeCompare(mac.Sum(nil), f.mac) != 1 {
		if f.encryption != "none" {
			return nil, errors.New("ppk: wrong passphrase (or the file is damaged)")
		}
		return nil, errors.New("ppk: the file is damaged or was changed (MAC mismatch)")
	}
	key, err := ppkKey(f.algo, f.public, priv)
	if err != nil {
		return nil, err
	}
	return ssh.NewSignerFromKey(key)
}

type sshReader struct {
	b   []byte
	err error
}

func (r *sshReader) bytes() []byte {
	if r.err != nil {
		return nil
	}
	if len(r.b) < 4 {
		r.err = errors.New("ppk: truncated key blob")
		return nil
	}
	n := binary.BigEndian.Uint32(r.b)
	if uint64(n) > uint64(len(r.b)-4) {
		r.err = errors.New("ppk: truncated key blob")
		return nil
	}
	v := r.b[4 : 4+n]
	r.b = r.b[4+n:]
	return v
}

func (r *sshReader) mpint() *big.Int {
	v := r.bytes()
	if r.err != nil {
		return nil
	}
	if len(v) > 0 && v[0]&0x80 != 0 {
		r.err = errors.New("ppk: negative integer in key blob")
		return nil
	}
	return new(big.Int).SetBytes(v)
}

func ppkKey(algo string, public, private []byte) (any, error) {
	pub := &sshReader{b: public}
	if string(pub.bytes()) != algo {
		return nil, errors.New("ppk: public blob does not match the key type")
	}
	priv := &sshReader{b: private}
	switch algo {
	case "ssh-ed25519":
		pk := pub.bytes()
		seed := priv.bytes()
		if pub.err != nil || priv.err != nil {
			return nil, errors.Join(pub.err, priv.err)
		}
		// PuTTY writes the seed as a little-endian unsigned integer of minimal length (put_mp_le_unsigned), so a
		// seed ending in zero bytes is shorter: pad it on the right.
		if len(pk) != ed25519.PublicKeySize || len(seed) == 0 || len(seed) > ed25519.SeedSize {
			return nil, errors.New("ppk: bad ed25519 key")
		}
		full := make([]byte, ed25519.SeedSize)
		copy(full, seed)
		key := ed25519.NewKeyFromSeed(full)
		clear(full)
		if !bytes.Equal(key.Public().(ed25519.PublicKey), pk) {
			return nil, errors.New("ppk: private key does not match the public key")
		}
		return key, nil
	case "ssh-rsa":
		e := pub.mpint()
		n := pub.mpint()
		d := priv.mpint()
		p := priv.mpint()
		q := priv.mpint()
		if pub.err != nil || priv.err != nil {
			return nil, errors.Join(pub.err, priv.err)
		}
		if !e.IsInt64() || e.Int64() < 3 || e.Int64() > 1<<31-1 {
			return nil, errors.New("ppk: bad RSA exponent")
		}
		key := &rsa.PrivateKey{PublicKey: rsa.PublicKey{N: n, E: int(e.Int64())}, D: d, Primes: []*big.Int{p, q}}
		if err := key.Validate(); err != nil {
			return nil, fmt.Errorf("ppk: bad RSA key: %v", err)
		}
		key.Precompute()
		return key, nil
	case "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521":
		curveName := string(pub.bytes())
		point := pub.bytes()
		d := priv.mpint()
		if pub.err != nil || priv.err != nil {
			return nil, errors.Join(pub.err, priv.err)
		}
		var curve elliptic.Curve
		var ecdhCurve ecdh.Curve
		switch curveName {
		case "nistp256":
			curve, ecdhCurve = elliptic.P256(), ecdh.P256()
		case "nistp384":
			curve, ecdhCurve = elliptic.P384(), ecdh.P384()
		case "nistp521":
			curve, ecdhCurve = elliptic.P521(), ecdh.P521()
		}
		if curve == nil || "ecdsa-sha2-"+curveName != algo {
			return nil, errors.New("ppk: bad ECDSA curve")
		}
		size := (curve.Params().BitSize + 7) / 8
		if d.Sign() <= 0 || d.Cmp(curve.Params().N) >= 0 {
			return nil, errors.New("ppk: bad ECDSA key")
		}
		dBytes := d.FillBytes(make([]byte, size))
		defer clear(dBytes)
		ek, err := ecdhCurve.NewPrivateKey(dBytes)
		if err != nil {
			return nil, fmt.Errorf("ppk: bad ECDSA key: %v", err)
		}
		if !bytes.Equal(ek.PublicKey().Bytes(), point) {
			return nil, errors.New("ppk: private key does not match the public key")
		}
		key, err := ecdsa.ParseRawPrivateKey(curve, dBytes)
		if err != nil {
			return nil, fmt.Errorf("ppk: bad ECDSA key: %v", err)
		}
		return key, nil
	case "ssh-dss":
		return nil, errors.New("ppk: DSA keys are not supported (insecure); create an ed25519 key with PuTTYgen")
	}
	return nil, fmt.Errorf("ppk: unsupported key type %q", algo)
}
