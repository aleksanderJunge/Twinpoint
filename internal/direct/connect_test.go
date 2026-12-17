package direct

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"errors"
	"io"
	"net"
	"net/netip"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pion/stun/v3"
)

func randKey(n int) string { b := make([]byte, n); rand.Read(b); return encoding.EncodeToString(b) }
func keys() Keys           { return Keys{randKey(32), randKey(24)} }
func TestTickets(t *testing.T) {
	r := routes{netip.MustParseAddrPort("1.1.1.1:54321"), netip.MustParseAddrPort("[2606:4700:4700::1111]:54322")}
	sample := ticket{time.Now().Add(2 * time.Minute).Truncate(time.Second), keys(), sha256.Sum256([]byte("test")), r}
	code := sample.code()
	got, err := parse(code, public)
	if err != nil || got != sample {
		t.Fatalf("ticket round trip: %v", err)
	}
	reply := sample.reply(r)
	if rr, err := got.checkReply(reply, public); err != nil || rr != r {
		t.Fatal("reply round trip")
	}
	other := sample
	other.keys = keys()
	if _, err = other.checkReply(reply, public); err != ErrReply {
		t.Fatal("reused wrong reply")
	}
	for _, bad := range []string{reply, code + "a", code[:25] + "\n" + code[25:], strings.Repeat("a", 2048), "", code[:len(code)-2]} {
		if _, err = parse(bad, public); err == nil {
			t.Fatal("accepted malformed invite")
		}
	}
	sample.expiry = time.Now().Add(-time.Second)
	if _, err = parse(sample.code(), public); err != ErrExpired {
		t.Fatal("expired invite")
	}
	for _, bad := range []string{"0.0.0.0:3000", "1.1.1.1:22", "127.0.0.1:5678", "127.1.1.1:3456", "169.254.169.254:8080",
		"172.31.0.3:1111", "10.0.0.2:4050", "100.64.2.1:3067", "192.168.1.2:1055", "192.0.2.1:4072", "224.0.0.1:2026",
		"[::1]:4001", "[::ffff:192.168.0.45]:3555", "[fd00:1::5]:1066", "[ff02::1]:3232", "[2001:db8::1]:2048", "[fe80::2]:4096"} {
		addr := netip.MustParseAddrPort(bad)
		if public(addr) {
			t.Fatal("disallowed direct target", bad)
		}
		r := routes{}
		if addr.Addr().Is4() {
			r.v4 = addr
		} else {
			r.v6 = addr
		}
		disallowed := got
		disallowed.routes = r
		if _, err := parse(disallowed.code(), public); err == nil {
			t.Fatal("private in offer")
		}
		if _, err := got.checkReply(got.reply(r), public); err == nil {
			t.Fatal("private in reply")
		}
	}
}
func TestSTUN(t *testing.T) {
	msg := stun.MustBuild(stun.BindingSuccess, stun.TransactionID, stun.XORMappedAddress{IP: net.ParseIP("1.1.1.1"), Port: 24567})
	ap, ok := stunAddress(msg.Raw, msg.TransactionID)
	if !ok || ap.String() != "1.1.1.1:24567" {
		t.Fatal("incorrect address")
	}
	if _, ok := stunAddress(msg.Raw, [12]byte{}); ok {
		t.Fatal("wrong transaction")
	}
	if _, ok := stunAddress(msg.Raw[:9], msg.TransactionID); ok {
		t.Fatal("truncated reply")
	}
}
func loop(ap netip.AddrPort) bool { return ap.Addr().IsLoopback() && ap.Port() >= 1024 }
func udp(t *testing.T, ipv6 bool) *net.UDPConn {
	t.Helper()
	family, ip := "udp4", "127.0.0.1"
	if ipv6 {
		family, ip = "udp6", "::1"
	}
	s, err := net.ListenUDP(family, &net.UDPAddr{IP: net.ParseIP(ip)})
	if err != nil {
		if ipv6 {
			t.Skip("no IPv6 loopback")
		}
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}
func addr(s *net.UDPConn) netip.AddrPort { return s.LocalAddr().(*net.UDPAddr).AddrPort() }
func simulation(host, guest *path) network {
	return network{allow: loop, open: func(ctx context.Context, isGuest, v6Only bool) ([]*path, error) {
		if isGuest {
			return []*path{guest}, nil
		}
		return []*path{host}, nil
	}}
}

// A socket on either side of the two simulated home routers. Each router
// drops all traffic until its own endpoint has sent something in the other
// direction. The test fixture is restricted to local sockets.
func filtered(t *testing.T, block bool) (network, *atomic.Int64) {
	a, b, wa, wb := udp(t, false), udp(t, false), udp(t, false), udp(t, false)
	var openedA, openedB atomic.Bool
	dropped := &atomic.Int64{}
	forward := func(src, edge, other, dest *net.UDPConn, mine, theirs *atomic.Bool) {
		data := make([]byte, 65535)
		for {
			n, from, err := edge.ReadFromUDPAddrPort(data)
			if err != nil {
				return
			}
			if from != addr(src) {
				continue
			}
			mine.Store(true)
			if block || !theirs.Load() {
				dropped.Add(1)
				continue
			}
			other.WriteToUDPAddrPort(data[:n], addr(dest))
		}
	}
	go forward(a, wb, wa, b, &openedA, &openedB)
	go forward(b, wa, wb, a, &openedB, &openedA)
	return simulation(newPath(a, addr(wa), false), newPath(b, addr(wb), false)), dropped
}

func exchange(t *testing.T, nw network, needReply bool) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	k := keys()
	offer, err := nw.offer(ctx, k, false)
	if err != nil {
		t.Fatal(err)
	}
	accepted := make(chan net.Conn, 1)
	go func() { c, _ := offer.Accept(ctx); accepted <- c }()
	replied := false
	client, other, e := nw.join(ctx, offer.Code(), func(code string, exp int64) {
		replied = true
		if exp != offer.Expires() {
			t.Error("expiry mismatch")
		}
		if err := offer.UseReply("no"); err != ErrReply {
			t.Error("invalid reply")
		}
		if err := offer.UseReply(code); err != nil {
			t.Error(err)
		}
		if err := offer.UseReply(code); err != ErrReply {
			t.Error("duplicate reply")
		}
	})
	if e != nil {
		t.Fatal("joining", e)
	}
	defer client.Close()
	if other != k || replied != needReply {
		t.Fatal("incorrect invite or reply path")
	}
	host := <-accepted
	if host == nil {
		t.Fatal("host did not accept")
	}
	defer host.Close()
	cancel() // establishment deadline must not own a working session
	if _, err := offer.Accept(ctx); !errors.Is(err, ErrExpired) {
		t.Fatal("replayed invite")
	}
	host.SetDeadline(time.Now().Add(8 * time.Second))
	client.SetDeadline(time.Now().Add(8 * time.Second))
	data := make([]byte, 3900000)
	rand.Read(data)
	errch := make(chan error, 1)
	go func() { _, err := host.Write(data); errch <- err }()
	input := make([]byte, len(data))
	if _, err := io.ReadFull(client, input); err != nil || !bytes.Equal(input, data) {
		t.Fatal("large frames", err)
	}
	if err := <-errch; err != nil {
		t.Fatal(err)
	}
	if _, err := client.Write([]byte("drag")); err != nil {
		t.Fatal(err)
	}
	if _, err := io.ReadFull(host, input[:4]); err != nil || string(input[:4]) != "drag" {
		t.Fatal("event", err)
	}
}
func TestDirect(t *testing.T) {
	for _, v6 := range []bool{false, true} {
		family := "IPv4"
		if v6 {
			family = "IPv6"
		}
		t.Run(family, func(t *testing.T) {
			a, b := udp(t, v6), udp(t, v6)
			exchange(t, simulation(newPath(a, addr(a), v6), newPath(b, addr(b), v6)), false)
		})
	}
}
func TestRestrictedRouters(t *testing.T) {
	pair, dropped := filtered(t, false)
	exchange(t, pair, true)
	if dropped.Load() < 1 {
		t.Fatal("expected initial inbound filtering")
	}
}
func TestBlockedAndCancel(t *testing.T) {
	pair, _ := filtered(t, true)
	ctx, cancel := context.WithTimeout(context.Background(), 700*time.Millisecond)
	defer cancel()
	o, e := pair.offer(ctx, keys(), false)
	if e != nil {
		t.Fatal(e)
	}
	ended := make(chan error, 1)
	go func() { _, e := o.Accept(ctx); ended <- e }()
	if _, _, e := pair.join(ctx, o.Code(), nil); e == nil {
		t.Fatal("blocked router unexpectedly worked")
	}
	if e := <-ended; e == nil {
		t.Fatal("cancel failed")
	}
}
func TestLiveNATLoopback(t *testing.T) {
	if os.Getenv("TWINPOINT_NAT_TEST") != "1" {
		t.Skip("separate opt-in live network check")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	o, e := NewOffer(ctx, keys(), false)
	if e != nil {
		t.Fatal(e)
	}
	connected := make(chan net.Conn, 1)
	go func() { c, _ := o.Accept(ctx); connected <- c }()
	c, _, e := Connect(ctx, o.Code(), func(reply string, _ int64) { _ = o.UseReply(reply) })
	if e != nil {
		t.Fatal("this network did not provide a hairpin route", e)
	}
	defer c.Close()
	s := <-connected
	if s == nil {
		t.Fatal("no local peer")
	}
	defer s.Close()
	c.SetDeadline(time.Now().Add(3 * time.Second))
	s.SetDeadline(time.Now().Add(3 * time.Second))
	if _, err := s.Write([]byte("check")); err != nil {
		t.Fatal("write failed")
	}
	var buf [5]byte
	if _, err := io.ReadFull(c, buf[:]); err != nil || string(buf[:]) != "check" {
		t.Fatal("read failed")
	}
}
