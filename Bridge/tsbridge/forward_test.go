package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"errors"
	"io"
	"net"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

// echoServer start een lokale TCP-server die alles terugstuurt; vervangt het doel in het tailnet.
func echoServer(t *testing.T) string {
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
			go func() {
				defer c.Close()
				io.Copy(c, c)
			}()
		}
	}()
	return ln.Addr().String()
}

func plainDial(ctx context.Context, network, address string) (net.Conn, error) {
	var d net.Dialer
	return d.DialContext(ctx, network, address)
}

func TestForwardEchoesData(t *testing.T) {
	target := echoServer(t)
	f, err := StartForwarder("127.0.0.1:0", target, 0, plainDial, t.Logf)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if f.Port() == 0 {
		t.Fatal("poort 0 teruggegeven")
	}

	c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	payload := make([]byte, 256*1024)
	rand.Read(payload)
	go c.Write(payload)
	got := make([]byte, len(payload))
	c.SetReadDeadline(time.Now().Add(10 * time.Second))
	if _, err := io.ReadFull(c, got); err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatal("teruggestuurde data wijkt af")
	}
}

func TestForwardHandlesParallelConnections(t *testing.T) {
	target := echoServer(t)
	f, err := StartForwarder("127.0.0.1:0", target, 0, plainDial, t.Logf)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()

	var wg sync.WaitGroup
	errs := make(chan error, 10)
	for i := 0; i < 10; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())))
			if err != nil {
				errs <- err
				return
			}
			defer c.Close()
			msg := []byte(strings.Repeat(itoa(i), 1000))
			c.Write(msg)
			got := make([]byte, len(msg))
			c.SetReadDeadline(time.Now().Add(10 * time.Second))
			if _, err := io.ReadFull(c, got); err != nil {
				errs <- err
				return
			}
			if !bytes.Equal(got, msg) {
				errs <- errors.New("data wijkt af")
			}
		}(i)
	}
	wg.Wait()
	close(errs)
	for err := range errs {
		t.Error(err)
	}
}

func TestCloseDropsOpenConnections(t *testing.T) {
	target := echoServer(t)
	f, err := StartForwarder("127.0.0.1:0", target, 0, plainDial, t.Logf)
	if err != nil {
		t.Fatal(err)
	}
	c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	c.Write([]byte("x"))
	buf := make([]byte, 1)
	c.SetReadDeadline(time.Now().Add(5 * time.Second))
	if _, err := io.ReadFull(c, buf); err != nil {
		t.Fatal(err)
	}

	closed := make(chan struct{})
	go func() { f.Close(); close(closed) }()
	select {
	case <-closed:
	case <-time.After(5 * time.Second):
		t.Fatal("Close blijft hangen met een open verbinding")
	}
	c.SetReadDeadline(time.Now().Add(5 * time.Second))
	if _, err := c.Read(buf); err == nil {
		t.Fatal("verbinding na Close nog open")
	}
	if _, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())), time.Second); err == nil {
		t.Fatal("listener na Close nog bereikbaar")
	}
}

func TestCloseCancelsDialInProgress(t *testing.T) {
	dialing := make(chan struct{})
	hang := func(ctx context.Context, network, address string) (net.Conn, error) {
		close(dialing)
		<-ctx.Done() // a target that never answers
		return nil, ctx.Err()
	}
	f, err := StartForwarder("127.0.0.1:0", "10.0.0.1:3389", 0, hang, t.Logf)
	if err != nil {
		t.Fatal(err)
	}
	c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	<-dialing
	start := time.Now()
	f.Close()
	if d := time.Since(start); d > 2*time.Second {
		t.Fatalf("Close took %v", d)
	}
}

func TestDialFailureClosesLocalConnection(t *testing.T) {
	failDial := func(ctx context.Context, network, address string) (net.Conn, error) {
		return nil, errors.New("doel onbereikbaar")
	}
	f, err := StartForwarder("127.0.0.1:0", "100.64.0.1:3389", 0, failDial, t.Logf)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.1", itoa(f.Port())))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	c.SetReadDeadline(time.Now().Add(5 * time.Second))
	if _, err := c.Read(make([]byte, 1)); err == nil {
		t.Fatal("verwacht dat de lokale verbinding gesloten wordt")
	}
}

func TestEmptyTargetRejected(t *testing.T) {
	if _, err := StartForwarder("127.0.0.1:0", "", 0, plainDial, nil); err == nil {
		t.Fatal("leeg doel geaccepteerd")
	}
}

func TestRedactSecrets(t *testing.T) {
	// Nep-keys, in stukken opgebouwd zodat secret scanners (GitHub) ze niet voor echte keys aanzien.
	prefix := "tsk" + "ey-"
	fakeAuth := prefix + "auth-kABC123-XYZsecret"
	fakeClient := prefix + "client-other-999"
	r := newRedactor(fakeAuth)
	got := r.redact("login met " + fakeAuth + " en " + fakeClient + " klaar")
	if strings.Contains(got, "XYZsecret") || strings.Contains(got, "other-999") {
		t.Fatalf("secret niet gefilterd: %q", got)
	}
}

func itoa(i int) string {
	return strconv.Itoa(i)
}

func TestPendingOwnerChecksAreLimited(t *testing.T) {
	// The owner check blocks until released: at most maxPendingChecks may run at the same time, however many
	// connections come in. After the release every connection is handled (and refused here).
	release := make(chan struct{})
	var mu sync.Mutex
	running, peak, total := 0, 0, 0
	check := func(c net.Conn, pid uint32) (bool, error) {
		mu.Lock()
		running++
		total++
		if running > peak {
			peak = running
		}
		mu.Unlock()
		<-release
		mu.Lock()
		running--
		mu.Unlock()
		return false, nil
	}
	f, err := startForwarder("127.0.0.2:0", "x:1", 1, plainDial, t.Logf, check)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	const conns = maxPendingChecks + 4
	var clients []net.Conn
	for i := 0; i < conns; i++ {
		c, err := net.Dial("tcp", net.JoinHostPort("127.0.0.2", itoa(f.Port())))
		if err != nil {
			t.Fatal(err)
		}
		clients = append(clients, c)
	}
	defer func() {
		for _, c := range clients {
			c.Close()
		}
	}()
	time.Sleep(300 * time.Millisecond)
	mu.Lock()
	if peak != maxPendingChecks {
		t.Errorf("checks in progress: %d, expected exactly %d", peak, maxPendingChecks)
	}
	mu.Unlock()
	close(release)
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		mu.Lock()
		done := total == conns && running == 0
		mu.Unlock()
		if done {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("not every connection was checked after the release (%d of %d)", total, conns)
}
