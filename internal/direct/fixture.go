//go:build twinpointtest

// Dedicated integration test binaries never use STUN or contact a public
// address. Production builds omit this file and reject loopback tickets.
package direct

import (
	"context"
	"net"
	"net/netip"
	"os"
	"sync/atomic"
	"time"
)

// Test builds only. Delay datagrams, not application callbacks, so TLS,
// acknowledgements, congestion control and retransmission are all exercised.
// Keep memory bounded even if a test times out with images in flight.
type homeLink struct {
	net.PacketConn
	seq    atomic.Uint64
	queued atomic.Int32
}

func (c *homeLink) WriteTo(p []byte, addr net.Addr) (int, error) {
	n := c.seq.Add(1)
	if n%113 == 0 {
		return len(p), nil
	}
	if c.queued.Add(1) > 512 {
		c.queued.Add(-1)
		return len(p), nil
	}
	data := append([]byte(nil), p...)
	// Roughly 70ms RTT with occasional jitter and 0.9% loss in each direction.
	delay := 35 * time.Millisecond
	if n%41 == 0 {
		delay += 12 * time.Millisecond
	}
	time.AfterFunc(delay, func() {
		defer c.queued.Add(-1)
		_, _ = c.PacketConn.WriteTo(data, addr)
	})
	return len(p), nil
}

func init() {
	internet = network{
		allow: func(a netip.AddrPort) bool { return a.Addr() == netip.MustParseAddr("127.0.0.1") && a.Port() >= 1024 },
		open: func(ctx context.Context, guest, v6Only bool) ([]*path, error) {
			sock, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
			if err != nil {
				return nil, err
			}
			p := newPath(sock, sock.LocalAddr().(*net.UDPAddr).AddrPort(), false)
			if os.Getenv("TWINPOINT_TEST_LINK") == "home" {
				p.transport.Conn = &homeLink{PacketConn: sock}
			}
			p.waitForReply = !guest
			return []*path{p}, nil
		},
	}
}
