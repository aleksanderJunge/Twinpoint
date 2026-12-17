// Package direct opens a single private, reliable stream between two people.
// The only user-provided routing data is a bounded pair of public UDP endpoints.
// The room's pinned TLS connection runs on top of the resulting QUIC stream.
package direct

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"net/netip"
	"strings"
	"time"
)

const (
	Prefix      = "twinpoint3-"
	ReplyPrefix = "twinpoint3r-"
	lifetime    = 5 * time.Minute
)

var (
	encoding     = base64.RawURLEncoding.Strict()
	ErrInvite    = errors.New("Paste a complete Internet invite from Twinpoint 0.3.")
	ErrReply     = errors.New("This reply does not match the current invite. Ask the guest to copy their reply again.")
	ErrExpired   = errors.New("The Internet invite expired. Ask the host to create a new one.")
	ErrRoute     = errors.New("No direct route. Try another home network or phone hotspot. Some routers block direct UDP connections.")
	ErrDiscovery = errors.New("No public address found. Check your Internet connection and UDP access, or use a local room.")
	ErrIPv6      = errors.New("No usable public IPv6 address. Try Internet with address discovery instead.")
	ErrAuth      = errors.New("Could not verify the other computer. Exchange a fresh invite privately.")
)

// The production build has no switch, command-line option or environment
// variable for accepting private or loopback addresses in an Internet ticket.
var excluded = []netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"), netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("192.0.0.0/24"), netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("192.88.99.0/24"), netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"), netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"), netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001:db8::/32"), netip.MustParsePrefix("2002::/16"),
	netip.MustParsePrefix("3fff::/20"),
}
var ipv6Public = netip.MustParsePrefix("2000::/3")

func public(ap netip.AddrPort) bool {
	a := ap.Addr()
	if ap.Port() < 1024 || a.Zone() != "" || !a.IsGlobalUnicast() || a.IsPrivate() ||
		(!a.Is4() && !ipv6Public.Contains(a)) {
		return false
	}
	for _, p := range excluded {
		if p.Contains(a) {
			return false
		}
	}
	return true
}

type routes struct{ v4, v6 netip.AddrPort }

func (r routes) get(ipv6 bool) netip.AddrPort {
	if ipv6 {
		return r.v6
	}
	return r.v4
}
func (r routes) appendTo(b []byte) []byte {
	var flags byte
	if r.v4.IsValid() {
		flags |= 1
	}
	if r.v6.IsValid() {
		flags |= 2
	}
	b = append(b, flags)
	for _, ap := range []netip.AddrPort{r.v4, r.v6} {
		if ap.IsValid() {
			b = append(b, ap.Addr().AsSlice()...)
			b = binary.BigEndian.AppendUint16(b, ap.Port())
		}
	}
	return b
}
func parseRoutes(b []byte, allow func(netip.AddrPort) bool) (r routes, ok bool) {
	if len(b) == 0 || b[0] < 1 || b[0] > 3 {
		return
	}
	flags := b[0]
	b = b[1:]
	for i, sz := range []int{4, 16} {
		if flags&(1<<i) == 0 {
			continue
		}
		if len(b) < sz+2 {
			return
		}
		a, _ := netip.AddrFromSlice(b[:sz])
		ap := netip.AddrPortFrom(a, binary.BigEndian.Uint16(b[sz:]))
		if !allow(ap) {
			return
		}
		if i == 0 {
			r.v4 = ap
		} else {
			r.v6 = ap
		}
		b = b[sz+2:]
	}
	return r, len(b) == 0
}

type Keys struct{ Pin, Secret string }
type ticket struct {
	expiry time.Time
	keys   Keys
	cert   [32]byte
	routes routes
}

func (t ticket) code() string {
	b := binary.BigEndian.AppendUint32(nil, uint32(t.expiry.Unix()))
	b = append(b, t.cert[:]...)
	pin, _ := encoding.DecodeString(t.keys.Pin)
	key, _ := encoding.DecodeString(t.keys.Secret)
	b = append(b, pin...)
	b = append(b, key...)
	b = t.routes.appendTo(b)
	check := sha256.Sum256(b)
	return Prefix + encoding.EncodeToString(append(b, check[:8]...))
}
func parse(code string, allow func(netip.AddrPort) bool) (ticket, error) {
	var t ticket
	if len(code) > 220 || !strings.HasPrefix(code, Prefix) {
		return t, ErrInvite
	}
	b, err := encoding.DecodeString(code[len(Prefix):])
	if err != nil || len(b) < 107 {
		return t, ErrInvite
	}
	end := len(b) - 8
	check := sha256.Sum256(b[:end])
	if !hmac.Equal(check[:8], b[end:]) {
		return t, ErrInvite
	}
	r, ok := parseRoutes(b[92:end], allow)
	if !ok {
		return t, ErrInvite
	}
	t.routes = r
	t.expiry = time.Unix(int64(binary.BigEndian.Uint32(b[:4])), 0)
	copy(t.cert[:], b[4:36])
	t.keys = Keys{encoding.EncodeToString(b[36:68]), encoding.EncodeToString(b[68:92])}
	if t.code() != code {
		return ticket{}, ErrInvite
	}
	if left := time.Until(t.expiry); left <= 0 || left > lifetime+time.Minute {
		return ticket{}, ErrExpired
	}
	return t, nil
}

// Domain separation binds every message to this invite, direction and purpose.
// No discovery server sees a room key or any room-specific identifier.
func (t ticket) tag(purpose string, body []byte) []byte {
	h := hmac.New(sha256.New, []byte(t.keys.Secret))
	h.Write([]byte("Twinpoint/3/" + purpose + "\x00"))
	h.Write([]byte(t.code()))
	h.Write([]byte{0})
	h.Write(body)
	return h.Sum(nil)
}
func (t ticket) reply(r routes) string {
	b := r.appendTo(nil)
	return ReplyPrefix + encoding.EncodeToString(append(b, t.tag("reply", b)...))
}
func (t ticket) checkReply(code string, allow func(netip.AddrPort) bool) (routes, error) {
	if time.Now().After(t.expiry) {
		return routes{}, ErrExpired
	}
	if len(code) > 112 || !strings.HasPrefix(code, ReplyPrefix) {
		return routes{}, ErrReply
	}
	b, err := encoding.DecodeString(code[len(ReplyPrefix):])
	if err != nil || len(b) < 39 {
		return routes{}, ErrReply
	}
	r, ok := parseRoutes(b[:len(b)-32], allow)
	if !ok || !hmac.Equal([]byte(t.reply(r)), []byte(code)) {
		return routes{}, ErrReply
	}
	if (r.v4.IsValid() && !t.routes.v4.IsValid()) || (r.v6.IsValid() && !t.routes.v6.IsValid()) {
		return routes{}, ErrReply
	}
	return r, nil
}
