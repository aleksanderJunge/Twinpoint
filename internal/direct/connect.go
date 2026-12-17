package direct

import (
	"context"
	"crypto/hmac"
	"crypto/tls"
	"net"
	"net/netip"
	"sync/atomic"
	"time"

	"github.com/pion/stun/v3"
)

// These small reachability checks share QUIC's socket. No traffic is
// amplified. A host never answers an unauthenticated check. Replies are
// only needed when incoming connections are filtered by the host's NAT.
const (
	knock byte = 1
	ready byte = 2
	open  byte = 3
)

func marker(t ticket, kind byte) []byte {
	return append([]byte{kind, 'T', 'P', 3}, t.tag("route", []byte{kind})...)
}

type event struct {
	p    *path
	from netip.AddrPort
	kind byte
}

func readChecks(ctx context.Context, p *path, t ticket, allow func(netip.AddrPort) bool, host bool, ch chan<- event) {
	expected := [4][]byte{nil, marker(t, knock), marker(t, ready), marker(t, open)}
	var b [64]byte
	var last time.Time
	for ctx.Err() == nil {
		n, a, err := p.transport.ReadNonQUICPacket(ctx, b[:])
		if err != nil {
			return
		}
		src, ok := a.(*net.UDPAddr)
		if !ok || !allow(src.AddrPort()) || n != 36 {
			continue
		}
		k := b[0]
		if k < knock || k > open || host != (k == knock) || !hmac.Equal(expected[k], b[:n]) {
			continue
		}
		if time.Since(last) < 40*time.Millisecond {
			continue
		}
		last = time.Now()
		select {
		case ch <- event{p, src.AddrPort(), k}:
		case <-ctx.Done():
			return
		}
	}
}
func keepMappings(paths []*path) {
	for _, p := range paths {
		if p.server.IsValid() {
			if msg, e := stun.Build(stun.TransactionID, stun.BindingRequest); e == nil {
				p.send(msg.Raw, p.server)
			}
		}
	}
}
func probe(paths []*path, t ticket, k byte, dest routes) {
	for _, p := range paths {
		p.send(marker(t, k), dest.get(p.ipv6))
	}
}
func closeOthers(paths []*path, keep *stream) {
	for _, p := range paths {
		if keep == nil || p != keep.path {
			p.close()
		}
	}
}

type Offer struct {
	t                ticket
	paths            []*path
	cert             tls.Certificate
	allow            func(netip.AddrPort) bool
	replies          chan routes
	replied, started atomic.Bool
}

func NewOffer(ctx context.Context, keys Keys, v6Only bool) (*Offer, error) {
	return internet.offer(ctx, keys, v6Only)
}
func (nw network) offer(ctx context.Context, keys Keys, v6Only bool) (*Offer, error) {
	pin, err := encoding.DecodeString(keys.Pin)
	secret, e := encoding.DecodeString(keys.Secret)
	if err != nil || e != nil || len(pin) != 32 || len(secret) != 24 || encoding.EncodeToString(pin) != keys.Pin ||
		encoding.EncodeToString(secret) != keys.Secret {
		return nil, ErrInvite
	}
	cert, id, err := identity()
	if err != nil {
		return nil, ErrAuth
	}
	paths, err := nw.open(ctx, false, v6Only)
	if err != nil {
		return nil, err
	}
	t := ticket{expiry: time.Now().Add(lifetime).Truncate(time.Second), keys: keys, cert: id, routes: routesFor(paths)}
	return &Offer{t: t, paths: paths, cert: cert, allow: nw.allow, replies: make(chan routes, 1)}, nil
}
func (o *Offer) Code() string   { return o.t.code() }
func (o *Offer) Expires() int64 { return o.t.expiry.Unix() }
func (o *Offer) UseReply(code string) error {
	r, err := o.t.checkReply(code, o.allow)
	if err != nil {
		return err
	}
	if !o.replied.CompareAndSwap(false, true) {
		return ErrReply
	}
	o.replies <- r
	return nil
}

// Accept consumes the offer exactly once. Cancel the context to revoke it.
// On success the caller owns only the winning stream and its socket.
func (o *Offer) Accept(ctx context.Context) (net.Conn, error) {
	if !o.started.CompareAndSwap(false, true) {
		return nil, ErrExpired
	}
	var winner *stream
	defer func() { closeOthers(o.paths, winner) }()
	ctx, cancel := context.WithDeadline(ctx, o.t.expiry)
	defer cancel()
	events := make(chan event, 8)
	incoming := make(chan *stream)
	gates := map[*path]*gate{}
	for _, p := range o.paths {
		g := &gate{}
		l, err := g.listen(p, o.cert)
		if err != nil {
			continue
		}
		defer l.Close()
		gates[p] = g
		go readChecks(ctx, p, o.t, o.allow, true, events)
		go acceptStreams(ctx, p, l, o.t, incoming)
	}
	if len(gates) == 0 {
		return nil, ErrRoute
	}
	keep := time.NewTicker(12 * time.Second)
	defer keep.Stop()
	var sentTo routes
	var retry, timeout <-chan time.Time
	ack := marker(o.t, ready)
	for {
		select {
		case <-ctx.Done():
			return nil, ErrExpired
		case <-keep.C:
			keepMappings(o.paths)
		case r := <-o.replies:
			sentTo = r
			probe(o.paths, o.t, open, r)
			retry = time.After(400 * time.Millisecond)
			timeout = time.After(25 * time.Second)
		case <-retry:
			probe(o.paths, o.t, open, sentTo)
			retry = time.After(800 * time.Millisecond)
		case <-timeout:
			return nil, ErrRoute
		case e := <-events:
			if e.p.waitForReply && !sentTo.get(e.p.ipv6).IsValid() {
				continue
			}
			gates[e.p].allowed.Store(&e.from)
			e.p.send(ack, e.from)
		case s := <-incoming:
			if ctx.Err() != nil {
				s.Close()
				return nil, ErrExpired
			}
			if _, err := s.Write([]byte{1}); err != nil {
				return nil, ErrRoute
			}
			winner = s
			return s, nil
		}
	}
}

// Connect attempts an unsolicited direct path first. If the host needs to
// send traffic too, give the user a compact, invite-bound return code.
func Connect(ctx context.Context, code string, onReply func(string, int64)) (net.Conn, Keys, error) {
	return internet.join(ctx, code, onReply)
}
func (nw network) join(ctx context.Context, code string, onReply func(string, int64)) (net.Conn, Keys, error) {
	t, err := parse(code, nw.allow)
	if err != nil {
		return nil, Keys{}, err
	}
	ctx, cancel := context.WithDeadline(ctx, t.expiry)
	defer cancel()
	all, err := nw.open(ctx, true, !t.routes.v4.IsValid())
	if err != nil {
		return nil, Keys{}, err
	}
	var winner *stream
	defer func() { closeOthers(all, winner) }()
	var paths []*path
	events := make(chan event, 8)
	for _, p := range all {
		if !t.routes.get(p.ipv6).IsValid() {
			continue
		}
		paths = append(paths, p)
		go readChecks(ctx, p, t, nw.allow, false, events)
	}
	if len(paths) == 0 {
		return nil, Keys{}, ErrRoute
	}
	local := routesFor(paths)
	canReply := local.v4.IsValid() || local.v6.IsValid()
	show := time.NewTimer(1600 * time.Millisecond)
	defer show.Stop()
	start := time.Now()
	tick := time.NewTicker(420 * time.Millisecond)
	defer tick.Stop()
	keep := time.NewTicker(12 * time.Second)
	defer keep.Stop()
	probe(paths, t, knock, t.routes)
	var attempts int
	var attempted [2]bool
	for {
		select {
		case <-ctx.Done():
			if time.Now().After(t.expiry) {
				return nil, Keys{}, ErrExpired
			}
			return nil, Keys{}, ErrRoute
		case <-show.C:
			if canReply && onReply != nil {
				onReply(t.reply(local), t.expiry.Unix())
			}
		case <-keep.C:
			keepMappings(paths)
		case <-tick.C:
			if time.Since(start) > 12*time.Second {
				if !canReply || attempts > 0 {
					return nil, Keys{}, ErrRoute
				}
				tick.Reset(1700 * time.Millisecond)
			}
			probe(paths, t, knock, t.routes)
		case e := <-events:
			if e.kind == open {
				e.p.send(marker(t, knock), e.from)
				continue
			}
			idx := 0
			if e.p.ipv6 {
				idx = 1
			}
			if attempted[idx] {
				continue
			}
			attempted[idx] = true
			attempts++
			s, err := e.p.dial(ctx, e.from, t)
			if err == nil {
				winner = s
				return s, t.keys, nil
			}
			if attempts >= len(paths) {
				return nil, Keys{}, ErrRoute
			}
		}
	}
}
