package direct

import (
	"context"
	"net"
	"net/netip"
	"time"

	"github.com/pion/stun/v3"
	quic "github.com/quic-go/quic-go"
)

// A path always uses the SAME UDP socket for address discovery, the initial
// authenticated reachability check, and QUIC. There is no relay fallback.
type path struct {
	socket          *net.UDPConn
	transport       *quic.Transport
	address, server netip.AddrPort
	ipv6            bool
	waitForReply    bool // deterministic inbound filtering in the loopback fixture
}
type network struct {
	open  func(context.Context, bool, bool) ([]*path, error)
	allow func(netip.AddrPort) bool
}

var internet = network{open: discover, allow: public}

func newPath(sock *net.UDPConn, ap netip.AddrPort, v6 bool) *path {
	return &path{socket: sock, address: ap, ipv6: v6,
		transport: &quic.Transport{Conn: sock, VerifySourceAddress: func(net.Addr) bool { return true }}}
}
func (p *path) close() { p.transport.Close(); p.socket.Close() }
func (p *path) send(data []byte, addr netip.AddrPort) {
	if addr.IsValid() {
		_, _ = p.transport.WriteTo(data, net.UDPAddrFromAddrPort(addr))
	}
}

func routesFor(paths []*path) routes {
	var r routes
	for _, p := range paths {
		if p.ipv6 {
			r.v6 = p.address
		} else {
			r.v4 = p.address
		}
	}
	return r
}

func stunAddress(raw []byte, tx [12]byte) (netip.AddrPort, bool) {
	var m stun.Message
	var external stun.XORMappedAddress
	if len(raw) > 1200 || stun.Decode(raw, &m) != nil || m.TransactionID != tx ||
		m.Type != stun.BindingSuccess || external.GetFrom(&m) != nil || external.Port < 1024 || external.Port > 65535 {
		return netip.AddrPort{}, false
	}
	addr, ok := netip.AddrFromSlice(external.IP)
	if !ok || !addr.Unmap().Is4() {
		return netip.AddrPort{}, false
	}
	ap := netip.AddrPortFrom(addr.Unmap(), uint16(external.Port))
	return ap, public(ap)
}

// UDP connect without sending any datagrams is just an OS route lookup. In
// IPv6-only mode no DNS, STUN or other discovery traffic leaves the machine.
func sourceIP(v6 bool) net.IP {
	network, dest := "udp4", "1.1.1.1"
	if v6 {
		network, dest = "udp6", "2606:4700:4700::1111"
	}
	c, err := net.DialUDP(network, nil, &net.UDPAddr{IP: net.ParseIP(dest), Port: 3478})
	if err != nil {
		return nil
	}
	defer c.Close()
	return c.LocalAddr().(*net.UDPAddr).IP
}
func ipv4Path(ctx context.Context, guest bool) *path {
	sock, err := net.ListenUDP("udp4", &net.UDPAddr{IP: sourceIP(false)})
	if err != nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, 3800*time.Millisecond)
	defer cancel()
	// Bind requests carry only a fresh STUN transaction ID. Accept replies
	// only from the resolved service and for that exact transaction.
	dns, stop := context.WithTimeout(ctx, 1800*time.Millisecond)
	ips, _ := net.DefaultResolver.LookupNetIP(dns, "ip4", "stun.cloudflare.com")
	stop()
	var servers []netip.AddrPort
	for _, ip := range ips {
		ap := netip.AddrPortFrom(ip.Unmap(), 3478)
		if ap.Addr().Is4() && public(ap) {
			servers = append(servers, ap)
		}
	}
	var buf [1201]byte
	for i, delay := range []time.Duration{350, 650, 1000, 1400} {
		if len(servers) == 0 || ctx.Err() != nil {
			break
		}
		dest := servers[i%len(servers)]
		req, err := stun.Build(stun.TransactionID, stun.BindingRequest)
		if err != nil {
			break
		}
		if _, err = sock.WriteToUDPAddrPort(req.Raw, dest); err != nil {
			continue
		}
		end, _ := ctx.Deadline()
		if limit := time.Now().Add(delay * time.Millisecond); limit.Before(end) {
			end = limit
		}
		sock.SetReadDeadline(end)
		for ctx.Err() == nil && time.Now().Before(end) {
			n, src, e := sock.ReadFromUDPAddrPort(buf[:])
			if e != nil {
				break
			}
			if src != dest {
				continue
			}
			if ap, ok := stunAddress(buf[:n], req.TransactionID); ok {
				sock.SetReadDeadline(time.Time{})
				p := newPath(sock, ap, false)
				p.server = dest
				return p
			}
		}
	}
	sock.SetReadDeadline(time.Time{})
	ap := sock.LocalAddr().(*net.UDPAddr).AddrPort()
	if public(ap) {
		return newPath(sock, ap, false)
	}
	// An outbound guest may reach a host with permissive filtering even if
	// discovery is unavailable. Never put its private address into a reply.
	if guest {
		return newPath(sock, netip.AddrPort{}, false)
	}
	sock.Close()
	return nil
}
func discover(ctx context.Context, guest, v6Only bool) ([]*path, error) {
	var paths []*path
	if ip := sourceIP(true); ip != nil {
		if sock, err := net.ListenUDP("udp6", &net.UDPAddr{IP: ip}); err == nil {
			ap := sock.LocalAddr().(*net.UDPAddr).AddrPort()
			if public(ap) {
				paths = append(paths, newPath(sock, ap, true))
			} else {
				sock.Close()
			}
		}
	}
	if !v6Only {
		if p := ipv4Path(ctx, guest); p != nil {
			paths = append(paths, p)
		}
	}
	if ctx.Err() != nil {
		for _, p := range paths {
			p.close()
		}
		return nil, ctx.Err()
	}
	if len(paths) == 0 {
		if v6Only {
			return nil, ErrIPv6
		}
		return nil, ErrDiscovery
	}
	return paths, nil
}

// CheckNetwork runs the same discovery as a host but opens no room and
// returns no IP address, key or other networking identifier.
func CheckNetwork(ctx context.Context) (v4, v6 bool) {
	paths, _ := discover(ctx, false, false)
	for _, p := range paths {
		if p.ipv6 {
			v6 = true
		} else {
			v4 = true
		}
		p.close()
	}
	return
}
