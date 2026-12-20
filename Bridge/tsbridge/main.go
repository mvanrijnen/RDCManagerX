package main

// tsbridge.dll: C-API rond tailscale.com/tsnet voor RDCManagerX.
//
// Afspraken:
//   - Invoer is UTF-8 char*; returncodes zijn int32. Tekst gaat naar een buffer van de aanroeper; de functies geven
//     het aantal benodigde bytes (zonder afsluitende 0) terug. Is dat >= buflen, dan is de tekst afgekapt: opnieuw
//     aanroepen met een grotere buffer.
//   - Negatieve waarden zijn foutcodes (zie hieronder); de tekst via TsLastError (handle 0 = laatste Create-fout).
//   - Alle functies zijn thread-safe. TsNetClose vanuit een andere thread breekt een lopende TsNetUp af.
//   - De DLL mag niet ontladen worden (Go-runtime).

/*
#include <stdint.h>
*/
import "C"

import (
	"encoding/json"
	"errors"
	"os"
	"sync"
	"time"
	"unsafe"
)

const (
	codeOK            = 0
	codeInvalidHandle = -1
	codeInvalidArgs   = -2
	codeTimeout       = -3
	codeClosed        = -4
	codeFailed        = -5
	codeNotFound      = -6
	codeOffline       = -7
)

const bridgeVersion = "5" // 2: WireGuard, AllowPid; 3: security check (#47); 4: SSH jump host (#49); 5: .ppk, Pageant (#54)

// bridgeNode: a Tailscale node (node.go) or a plain WireGuard tunnel (wg.go) behind the same handles.
type bridgeNode interface {
	up(timeout time.Duration) error
	status() nodeStatus
	addForward(localAddr, target string) (int, error)
	forward(port int) *Forwarder
	checkTarget(address string) error
	lastResolved(address string) resolvedTarget
	removeForward(port int) error
	close()
	setErr(err error)
	lastError() string
}

var (
	nodesMu    sync.Mutex
	nodes      = map[int32]bridgeNode{}
	nextHandle int32
	createErr  string
)

func init() {
	// Geen logs naar de log-servers van Tailscale sturen (privacy); lokaal loggen gaat via Logf.
	os.Setenv("TS_NO_LOGS_NO_SUPPORT", "true")
}

func lookup(h C.int) bridgeNode {
	nodesMu.Lock()
	defer nodesMu.Unlock()
	return nodes[int32(h)]
}

func codeFor(err error) C.int {
	switch {
	case err == nil:
		return codeOK
	case errors.Is(err, errTimeout):
		return codeTimeout
	case errors.Is(err, errClosed):
		return codeClosed
	case errors.Is(err, errNotFound):
		return codeNotFound
	case errors.As(err, new(errOffline)):
		return codeOffline
	default:
		return codeFailed
	}
}

func writeBuf(buf *C.char, buflen C.int, s string) C.int {
	b := []byte(s)
	if buf != nil && buflen > 0 {
		dst := unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(buflen))
		n := copy(dst[:int(buflen)-1], b)
		dst[n] = 0
	}
	return C.int(len(b))
}

//export TsBridgeVersion
func TsBridgeVersion(buf *C.char, buflen C.int) C.int {
	return writeBuf(buf, buflen, bridgeVersion)
}

//export TsNetCreate
func TsNetCreate(configJSON *C.char) C.int {
	if configJSON == nil {
		return codeInvalidArgs
	}
	cfg := C.GoString(configJSON)
	var kind struct {
		Kind string `json:"kind"`
	}
	json.Unmarshal([]byte(cfg), &kind)
	var n bridgeNode
	var err error
	switch kind.Kind {
	case "", "tailscale":
		n, err = newNode(cfg)
	case "wireguard":
		n, err = newWgNode(cfg)
	case "ssh":
		n, err = newSSHNode(cfg)
	default:
		err = errors.New("onbekend soort netwerk")
	}
	nodesMu.Lock()
	defer nodesMu.Unlock()
	if err != nil {
		createErr = err.Error()
		return codeInvalidArgs
	}
	createErr = ""
	nextHandle++
	nodes[nextHandle] = n
	return C.int(nextHandle)
}

//export TsNetUp
func TsNetUp(h C.int, timeoutMs C.int) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	if timeoutMs <= 0 {
		timeoutMs = 60000
	}
	return codeFor(n.up(time.Duration(timeoutMs) * time.Millisecond))
}

//export TsNetGetStatus
func TsNetGetStatus(h C.int, buf *C.char, buflen C.int) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	data, _ := json.Marshal(n.status())
	return writeBuf(buf, buflen, string(data))
}

//export TsNetAddForward
func TsNetAddForward(h C.int, localAddr *C.char, target *C.char) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	if localAddr == nil || target == nil {
		return codeInvalidArgs
	}
	port, err := n.addForward(C.GoString(localAddr), C.GoString(target))
	n.setErr(err)
	if err != nil {
		return codeFor(err)
	}
	return C.int(port)
}

//export TsNetCheckTarget
func TsNetCheckTarget(h C.int, target *C.char) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	if target == nil {
		return codeInvalidArgs
	}
	err := n.checkTarget(C.GoString(target))
	n.setErr(err)
	return codeFor(err)
}

//export TsNetResolvedTarget
func TsNetResolvedTarget(h C.int, target *C.char, buf *C.char, buflen C.int) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	if target == nil {
		return codeInvalidArgs
	}
	data, _ := json.Marshal(n.lastResolved(C.GoString(target)))
	return writeBuf(buf, buflen, string(data))
}

// TsNetSecurityCheck collects what this Tailscale node can see of the tailnet's security (secaudit.go), with
// optional port probes to the targets in request (JSON, see securityRequest). It can take seconds (probes): call it
// from a background thread. The result is kept for TsNetSecurityResult.
//
//export TsNetSecurityCheck
func TsNetSecurityCheck(h C.int, request *C.char) C.int {
	bn := lookup(h)
	if bn == nil {
		return codeInvalidHandle
	}
	n, ok := bn.(*node)
	if !ok {
		bn.setErr(errors.New("the security check is only available for a Tailscale network"))
		return codeInvalidArgs
	}
	req := ""
	if request != nil {
		req = C.GoString(request)
	}
	res, err := n.securityCheck(req)
	n.setErr(err)
	if err != nil {
		return codeFor(err)
	}
	n.mu.Lock()
	n.secResult = res
	n.mu.Unlock()
	return codeOK
}

// TsNetSecurityResult writes the JSON of the last TsNetSecurityCheck (securityFacts); empty before the first one.
//
//export TsNetSecurityResult
func TsNetSecurityResult(h C.int, buf *C.char, buflen C.int) C.int {
	bn := lookup(h)
	if bn == nil {
		return codeInvalidHandle
	}
	n, ok := bn.(*node)
	if !ok {
		return codeInvalidArgs
	}
	n.mu.Lock()
	res := n.secResult
	n.mu.Unlock()
	return writeBuf(buf, buflen, res)
}

//export TsNetRemoveForward
func TsNetRemoveForward(h C.int, localPort C.int) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	return codeFor(n.removeForward(int(localPort)))
}

// TsNetAllowPid lets a child process of RDCManagerX (ssh.exe in a terminal tab) use forward localPort too. Refused
// for any process that is not our own direct child.
//
//export TsNetAllowPid
func TsNetAllowPid(h C.int, localPort C.int, pid C.uint32_t) C.int {
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	f := n.forward(int(localPort))
	if f == nil {
		return codeNotFound
	}
	child, err := isChildProcess(uint32(pid))
	if err == nil && !child {
		err = errors.New("proces is geen kindproces van RDCManagerX")
	}
	if err == nil {
		err = f.AllowPid(uint32(pid))
	}
	n.setErr(err)
	if err != nil {
		return codeInvalidArgs
	}
	return codeOK
}

// TsWgGenerateKey writes a new WireGuard private key (base64).
//
//export TsWgGenerateKey
func TsWgGenerateKey(buf *C.char, buflen C.int) C.int {
	k, err := wgGenerateKey()
	if err != nil {
		return codeFailed
	}
	return writeBuf(buf, buflen, k)
}

// TsWgPublicKey writes the public key (base64) of a private key (base64).
//
//export TsWgPublicKey
func TsWgPublicKey(private *C.char, buf *C.char, buflen C.int) C.int {
	if private == nil {
		return codeInvalidArgs
	}
	pub, err := wgPublicKey(C.GoString(private))
	if err != nil {
		return codeInvalidArgs
	}
	return writeBuf(buf, buflen, pub)
}

// TsSshProbeHostKey connects to the SSH jump host in configJSON (kind "ssh"; only host, port and user are used) just
// far enough to see its host key, and writes JSON (sshHostKeyInfo): status known/unknown/changed/error, the SHA256
// fingerprint and the key type. No authentication. Blocks for up to 30 s: call it from a background thread.
//
//export TsSshProbeHostKey
func TsSshProbeHostKey(configJSON *C.char, buf *C.char, buflen C.int) C.int {
	if configJSON == nil {
		return codeInvalidArgs
	}
	data, _ := json.Marshal(sshProbe(C.GoString(configJSON)))
	return writeBuf(buf, buflen, string(data))
}

// TsSshPageantPipe finds Pageant's OpenSSH agent pipe of this Windows user (served by a process of the same user)
// and writes JSON {"pipe": "//./pipe/pageant....", "error": ""} with the path in the form ssh.exe accepts for
// IdentityAgent, or an empty pipe and an error text.
//
//export TsSshPageantPipe
func TsSshPageantPipe(buf *C.char, buflen C.int) C.int {
	var res struct {
		Pipe  string `json:"pipe"`
		Error string `json:"error"`
	}
	pipe, err := pageantPipeForSsh()
	if err != nil {
		res.Error = err.Error()
	} else {
		res.Pipe = pipe
	}
	data, _ := json.Marshal(res)
	return writeBuf(buf, buflen, string(data))
}

//export TsNetClose
func TsNetClose(h C.int) C.int {
	nodesMu.Lock()
	n := nodes[int32(h)]
	delete(nodes, int32(h))
	nodesMu.Unlock()
	if n == nil {
		return codeInvalidHandle
	}
	n.close()
	return codeOK
}

//export TsLastError
func TsLastError(h C.int, buf *C.char, buflen C.int) C.int {
	if h == 0 {
		nodesMu.Lock()
		s := createErr
		nodesMu.Unlock()
		return writeBuf(buf, buflen, s)
	}
	n := lookup(h)
	if n == nil {
		return codeInvalidHandle
	}
	return writeBuf(buf, buflen, n.lastError())
}

func main() {}
