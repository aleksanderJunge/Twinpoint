//go:build twinpointtest

// Dedicated integration test binaries never use STUN or contact a public
// address. Production builds omit this file and reject loopback tickets.
package direct

import (
	"context"
	"net"
	"net/netip"
)

func init() {
	internet = network{
		allow: func(a netip.AddrPort) bool { return a.Addr() == netip.MustParseAddr("127.0.0.1") && a.Port() >= 1024 },
		open: func(ctx context.Context, guest, v6Only bool) ([]*path, error) {
			sock, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
			if err != nil {
				return nil, err
			}
			p := newPath(sock, sock.LocalAddr().(*net.UDPAddr).AddrPort(), false)
			p.waitForReply = !guest
			return []*path{p}, nil
		},
	}
}
