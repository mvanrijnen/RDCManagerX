package main

// Lokale TCP-forwarders: elke verbinding op de lokale listener wordt via DialFunc (in de DLL: tsnet.Server.Dial)
// doorgestuurd naar het doel in het tailnet. Los van tsnet, zodat het met een lokale echo-server te testen is.

import (
	"context"
	"errors"
	"io"
	"net"
	"strings"
	"sync"
	"time"
)

// DialFunc maakt een uitgaande verbinding naar het doel (in de DLL via het tailnet).
type DialFunc func(ctx context.Context, network, address string) (net.Conn, error)

// maxPendingChecks limits the accepted connections whose owner check has not finished yet. Another local process
// could otherwise open connections faster than they are checked (each check reads the whole TCP table). When the
// limit is reached, the accept loop waits; new connections queue in the listen backlog.
const maxPendingChecks = 4

// ownerCheck: does connection c come from process pid? (connFromPid; replaceable in tests).
type ownerCheck func(c net.Conn, pid uint32) (bool, error)

// Forwarder luistert op een lokaal adres en stuurt elke verbinding door naar Target.
type Forwarder struct {
	Target      string
	allowedPid  uint32 // 0 = elke verbinding; anders alleen verbindingen uit dit proces
	dial        DialFunc
	listener    net.Listener
	dialTimeout time.Duration
	logf        func(format string, args ...any)
	checkOwner  ownerCheck
	pending     chan struct{}   // semaphore: owner checks in progress (maxPendingChecks)
	ctx         context.Context // cancelled by Close: a dial in progress stops at once
	cancel      context.CancelFunc

	mu        sync.Mutex
	conns     map[net.Conn]struct{}
	extraPids map[uint32]struct{} // child processes allowed besides allowedPid (ssh.exe in a terminal tab)
	closed    bool
	wg        sync.WaitGroup
}

// AllowPid also accepts connections from process pid (a program RDCManagerX started itself, e.g. ssh.exe; the
// caller checks that it is our child). Only for a forwarder that checks owners.
func (f *Forwarder) AllowPid(pid uint32) error {
	if f.allowedPid == 0 {
		return errors.New("deze forward controleert geen processen")
	}
	if pid == 0 {
		return errors.New("ongeldig proces")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.extraPids == nil {
		f.extraPids = map[uint32]struct{}{}
	}
	f.extraPids[pid] = struct{}{}
	return nil
}

// allowedPids: allowedPid plus the child processes added with AllowPid.
func (f *Forwarder) allowedPids() []uint32 {
	f.mu.Lock()
	defer f.mu.Unlock()
	pids := []uint32{f.allowedPid}
	for pid := range f.extraPids {
		pids = append(pids, pid)
	}
	return pids
}

// ownedByAllowed: does the connection come from one of the allowed processes?
func (f *Forwarder) ownedByAllowed(c net.Conn) (bool, error) {
	var lastErr error
	for _, pid := range f.allowedPids() {
		ok, err := f.checkOwner(c, pid)
		if ok {
			return true, nil
		}
		if err != nil {
			lastErr = err
		}
	}
	return false, lastErr
}

// StartForwarder opent de listener op localAddr ("127.0.0.2:0" = vrije poort) en begint verbindingen te accepteren.
// Alleen loopback; de poort wordt exclusief geclaimd. allowedPid <> 0: alleen verbindingen uit dat proces.
func StartForwarder(localAddr, target string, allowedPid uint32, dial DialFunc, logf func(string, ...any)) (*Forwarder, error) {
	return startForwarder(localAddr, target, allowedPid, dial, logf, connFromPid)
}

func startForwarder(localAddr, target string, allowedPid uint32, dial DialFunc, logf func(string, ...any), check ownerCheck) (*Forwarder, error) {
	if target == "" {
		return nil, errors.New("geen doel opgegeven")
	}
	if logf == nil {
		logf = func(string, ...any) {}
	}
	if _, _, err := net.SplitHostPort(localAddr); err != nil {
		localAddr = net.JoinHostPort(strings.Trim(localAddr, "[]"), "0") // alleen een adres: vrije poort
	}
	if err := validateLoopbackListen(localAddr); err != nil {
		return nil, err
	}
	ln, err := listenExclusive(localAddr)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithCancel(context.Background())
	f := &Forwarder{
		ctx:         ctx,
		cancel:      cancel,
		Target:      target,
		allowedPid:  allowedPid,
		dial:        dial,
		listener:    ln,
		dialTimeout: 30 * time.Second,
		logf:        logf,
		checkOwner:  check,
		pending:     make(chan struct{}, maxPendingChecks),
		conns:       make(map[net.Conn]struct{}),
	}
	f.wg.Add(1)
	go f.acceptLoop()
	return f, nil
}

// Port is de lokale poort waarop de forwarder luistert.
func (f *Forwarder) Port() int {
	return f.listener.Addr().(*net.TCPAddr).Port
}

func (f *Forwarder) acceptLoop() {
	defer f.wg.Done()
	for {
		if f.allowedPid != 0 {
			f.pending <- struct{}{} // released by handle once the owner check is done
		}
		c, err := f.listener.Accept()
		if err != nil {
			if f.allowedPid != 0 {
				<-f.pending
			}
			if !f.isClosed() {
				f.logf("forward %d: accept: %v", f.Port(), err)
			}
			return
		}
		if !f.track(c) {
			if f.allowedPid != 0 {
				<-f.pending
			}
			c.Close()
			return
		}
		f.wg.Add(1)
		go f.handle(c)
	}
}

func (f *Forwarder) handle(local net.Conn) {
	defer f.wg.Done()
	defer f.untrack(local)
	defer local.Close()

	if f.allowedPid != 0 {
		ok, err := f.ownedByAllowed(local)
		<-f.pending
		if err != nil || !ok {
			// Een ander programma op deze pc probeert de tunnel te gebruiken: weigeren.
			f.logf("forward %d: verbinding van %s geweigerd (niet van RDCManagerX; %v)", f.Port(), local.RemoteAddr(), err)
			return
		}
	}

	ctx, cancel := context.WithTimeout(f.ctx, f.dialTimeout)
	remote, err := f.dial(ctx, "tcp", f.Target)
	cancel()
	if err != nil {
		f.logf("forward %d: verbinden met %s mislukt: %v", f.Port(), f.Target, err)
		return
	}
	if !f.track(remote) {
		remote.Close()
		return
	}
	defer f.untrack(remote)
	defer remote.Close()

	done := make(chan struct{}, 2)
	pipe := func(dst, src net.Conn) {
		io.Copy(dst, src)
		// Halve sluiting doorgeven waar mogelijk, zodat de andere kant zijn laatste data nog kan sturen.
		if cw, ok := dst.(interface{ CloseWrite() error }); ok {
			cw.CloseWrite()
		} else {
			dst.Close()
		}
		done <- struct{}{}
	}
	go pipe(remote, local)
	go pipe(local, remote)
	<-done
	<-done
}

func (f *Forwarder) track(c net.Conn) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.closed {
		return false
	}
	f.conns[c] = struct{}{}
	return true
}

func (f *Forwarder) untrack(c net.Conn) {
	f.mu.Lock()
	delete(f.conns, c)
	f.mu.Unlock()
}

func (f *Forwarder) isClosed() bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.closed
}

// Close stopt de listener en verbreekt alle lopende verbindingen; wacht tot alle goroutines klaar zijn.
func (f *Forwarder) Close() error {
	f.mu.Lock()
	if f.closed {
		f.mu.Unlock()
		return nil
	}
	f.closed = true
	// Without this Close would wait for the dial timeout, and closing a tab calls it on the main thread (#79).
	f.cancel()
	err := f.listener.Close()
	for c := range f.conns {
		c.Close()
	}
	f.mu.Unlock()
	f.wg.Wait()
	return err
}
