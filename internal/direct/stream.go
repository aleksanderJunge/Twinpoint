package direct

import (
	"context"
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	quic "github.com/quic-go/quic-go"
	"io"
	"math/big"
	"net"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"
)

const protocol = "twinpoint/3"

// One bidirectional stream per invite. The inner, certificate-pinned TLS
// layer still terminates in HostRoom, never in the Internet helper.
type stream struct {
	*quic.Stream
	connection *quic.Conn
	path       *path
	once       sync.Once
}

func (s *stream) LocalAddr() net.Addr  { return s.connection.LocalAddr() }
func (s *stream) RemoteAddr() net.Addr { return s.connection.RemoteAddr() }
func (s *stream) Close() error {
	s.once.Do(func() {
		s.connection.CloseWithError(0, "")
		s.path.close()
	})
	return nil
}
func options() *quic.Config {
	return &quic.Config{
		MaxIncomingStreams: 1, MaxIncomingUniStreams: -1, RequireStreamCreditRelease: true,
		MaxIdleTimeout: 18 * time.Second, HandshakeIdleTimeout: 4 * time.Second,
		KeepAlivePeriod: 5 * time.Second, InitialPacketSize: 1200,
		MaxConnectionReceiveWindow: 5 << 20, MaxStreamReceiveWindow: 4 << 20,
	}
}

func identity() (tls.Certificate, [32]byte, error) {
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return tls.Certificate{}, [32]byte{}, err
	}
	cert := x509.Certificate{SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Minute),
		NotAfter: time.Now().Add(lifetime + time.Minute), KeyUsage: x509.KeyUsageDigitalSignature}
	der, err := x509.CreateCertificate(rand.Reader, &cert, &cert, pub, key)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, sha256.Sum256(der), err
}

// This proof is different for every TLS session, including retries. Do not
// open the host's loopback connection until the invitation holder proves
// possession of the secret inside the authenticated channel.
func proof(conn *quic.Conn, t ticket) ([]byte, error) {
	state := conn.ConnectionState().TLS
	binding, err := state.ExportKeyingMaterial("EXPORTER-Twinpoint-Guest-v3", nil, 32)
	if err != nil {
		return nil, err
	}
	return t.tag("guest", binding), nil
}
func (p *path) dial(ctx context.Context, addr netip.AddrPort, t ticket) (*stream, error) {
	cfg := &tls.Config{
		MinVersion: tls.VersionTLS13, NextProtos: []string{protocol},
		InsecureSkipVerify: true, // private, ephemeral identity verified by exact certificate hash
		VerifyConnection: func(s tls.ConnectionState) error {
			if len(s.PeerCertificates) != 1 || sha256.Sum256(s.PeerCertificates[0].Raw) != t.cert {
				return ErrAuth
			}
			return nil
		},
	}
	ctx, cancel := context.WithTimeout(ctx, 7*time.Second)
	defer cancel()
	conn, err := p.transport.Dial(ctx, net.UDPAddrFromAddrPort(addr), cfg, options())
	if err != nil {
		return nil, err
	}
	s, err := conn.OpenStreamSync(ctx)
	if err == nil {
		dead, _ := ctx.Deadline()
		s.SetDeadline(dead)
		var body []byte
		if body, err = proof(conn, t); err == nil {
			if _, err = s.Write(body); err == nil {
				var ok [1]byte
				if _, err = io.ReadFull(s, ok[:]); err == nil && ok[0] == 1 {
					s.SetDeadline(time.Time{})
					return &stream{Stream: s, connection: conn, path: p}, nil
				}
			}
		}
	}
	conn.CloseWithError(1, "")
	return nil, ErrAuth
}

type gate struct {
	allowed atomic.Pointer[netip.AddrPort]
}

func (g *gate) listen(p *path, cert tls.Certificate) (*quic.Listener, error) {
	config := options()
	config.GetConfigForClient = func(info *quic.ClientInfo) (*quic.Config, error) {
		allowed := g.allowed.Load()
		peer, ok := info.RemoteAddr.(*net.UDPAddr)
		if !ok || allowed == nil || *allowed != peer.AddrPort() {
			return nil, ErrAuth
		}
		return nil, nil
	}
	return p.transport.Listen(&tls.Config{Certificates: []tls.Certificate{cert},
		MinVersion: tls.VersionTLS13, NextProtos: []string{protocol}, SessionTicketsDisabled: true}, config)
}

func acceptStreams(ctx context.Context, p *path, l *quic.Listener, t ticket, out chan<- *stream) {
	for ctx.Err() == nil {
		conn, err := l.Accept(ctx)
		if err != nil {
			return
		}
		until, cancel := context.WithTimeout(ctx, 4*time.Second)
		s, err := conn.AcceptStream(until)
		cancel()
		if err == nil {
			s.SetDeadline(time.Now().Add(3 * time.Second))
			var input [32]byte
			want, e := proof(conn, t)
			_, err = io.ReadFull(s, input[:])
			if err == nil && e == nil && hmac.Equal(want, input[:]) {
				s.SetDeadline(time.Time{})
				select {
				case out <- &stream{Stream: s, connection: conn, path: p}:
					return
				case <-ctx.Done():
				}
			}
		}
		conn.CloseWithError(1, "")
	}
}
