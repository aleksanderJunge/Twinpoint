// Optional portable guest. Build with go build Guest.go. All assets are
// embedded. The HTTP interface is accessible only over IPv4 loopback. The
// actual room connection uses TLS 1.3 and pins the host's entire certificate.
package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"embed"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os/exec"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/aleksanderJunge/Twinpoint/internal/direct"
)

//go:embed Resources/UI/index.html Resources/UI/style.css Resources/UI/app.js Resources/portable.js
var assets embed.FS

var inviteRE = regexp.MustCompile("^twinpoint://([0-9.]+):([1-9][0-9]{3,4})/([A-Za-z0-9_-]{43})#([A-Za-z0-9_-]{32})$")
var cgnat = netip.MustParsePrefix("100.64.0.0/10")

type invite struct{ addr, fingerprint, secret string }

func parseInvite(text string) (invite, bool) {
	m := inviteRE.FindStringSubmatch(strings.TrimSpace(text))
	if m == nil {
		return invite{}, false
	}
	ip, err := netip.ParseAddr(m[1])
	port, _ := strconv.Atoi(m[2])
	if err != nil || !ip.Is4() || port < 1024 || port > 65535 ||
		!(ip.IsPrivate() || ip.IsLinkLocalUnicast() || cgnat.Contains(ip) || m[1] == "127.0.0.1") {
		return invite{}, false
	}
	return invite{net.JoinHostPort(m[1], m[2]), m[3], m[4]}, true
}

func (i invite) tlsConfig() *tls.Config {
	// No public CA is involved. VerifyConnection runs inside the TLS
	// handshake before the guest sends the name, token, or any other data.
	return &tls.Config{
		MinVersion:         tls.VersionTLS13,
		InsecureSkipVerify: true, // replaced with mandatory exact pin below
		VerifyConnection: func(cs tls.ConnectionState) error {
			if len(cs.PeerCertificates) == 0 {
				return errors.New("missing room certificate")
			}
			hash := sha256.Sum256(cs.PeerCertificates[0].Raw)
			actual := base64.RawURLEncoding.EncodeToString(hash[:])
			if subtle.ConstantTimeCompare([]byte(actual), []byte(i.fingerprint)) != 1 {
				return errors.New("unexpected host certificate")
			}
			return nil
		},
	}
}

func (i invite) dial(ctx context.Context) (net.Conn, error) {
	dialer := tls.Dialer{Config: i.tlsConfig(), NetDialer: &net.Dialer{Timeout: 9 * time.Second}}
	return dialer.DialContext(ctx, "tcp4", i.addr)
}

type attempt struct {
	id      string
	code    string
	expires int64
	cancel  context.CancelFunc
}

func (s *portal) pair(ctx context.Context, a *attempt, code string) (net.Conn, invite, error) {
	stream, keys, err := direct.Connect(ctx, code, func(reply string, expires int64) {
		s.mu.Lock()
		defer s.mu.Unlock()
		if s.pending == a {
			a.code, a.expires = reply, expires
		}
	})
	if err != nil {
		switch err {
		case direct.ErrInvite, direct.ErrExpired, direct.ErrIPv6, direct.ErrDiscovery, direct.ErrAuth:
			return nil, invite{}, err
		}
		return nil, invite{}, direct.ErrRoute
	}
	inv := invite{fingerprint: keys.Pin, secret: keys.Secret}
	c := tls.Client(stream, inv.tlsConfig())
	handshake, stop := context.WithTimeout(ctx, 9*time.Second)
	defer stop()
	if err = c.HandshakeContext(handshake); err != nil {
		stream.Close()
		return nil, invite{}, direct.ErrAuth
	}
	return c, inv, nil
}

type peer struct {
	conn     net.Conn
	id       string
	incoming chan []byte
	polled   time.Time
	write    sync.Mutex
}

func (p *peer) send(payload []byte) error {
	if len(payload) > 16384 {
		return errors.New("oversize")
	}
	p.write.Lock()
	defer p.write.Unlock()
	buf := make([]byte, 4+len(payload))
	binary.BigEndian.PutUint32(buf, uint32(len(payload)))
	copy(buf[4:], payload)
	p.conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	_, err := p.conn.Write(buf)
	return err
}
func (p *peer) read() ([]byte, string, error) {
	p.conn.SetReadDeadline(time.Now().Add(20 * time.Second))
	var n uint32
	if err := binary.Read(p.conn, binary.BigEndian, &n); err != nil {
		return nil, "", err
	}
	if n > 4_000_000 || n < 2 {
		return nil, "", errors.New("bad packet")
	}
	payload := make([]byte, n)
	if _, err := io.ReadFull(p.conn, payload); err != nil {
		return nil, "", err
	}
	var header struct{ T string }
	if err := json.Unmarshal(payload, &header); err != nil {
		return nil, "", err
	}
	return payload, header.T, nil
}

type portal struct {
	host, token string
	mu          sync.Mutex
	active      *peer
	pending     *attempt
	last        time.Time
	shutdown    chan struct{}
	once        sync.Once
}

func (s *portal) close() { s.once.Do(func() { close(s.shutdown) }) }

func (s *portal) disconnect(p *peer) {
	s.mu.Lock()
	if s.active == p {
		s.active = nil
		s.last = time.Now()
	}
	s.mu.Unlock()
	p.conn.Close()
}
func (s *portal) listen(p *peer) {
	defer close(p.incoming)
	defer s.disconnect(p)
	admitted := false
	for {
		msg, t, err := p.read()
		if err != nil {
			return
		}
		switch t {
		case "beat":
			if p.send([]byte(`{"t":"beat"}`)) != nil {
				return
			}
		case "waiting":
		case "self":
			admitted = true
		case "roster", "state", "frame", "ink", "undo", "clearInk", "card", "delete", "gone", "cursor", "ping", "notice":
			if !admitted {
				return
			}
		default:
			continue
		}
		select {
		case p.incoming <- msg:
		default:
			return // bounded local queue
		}
	}
}

func (s *portal) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("X-Frame-Options", "DENY")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Cross-Origin-Resource-Policy", "same-origin")
	w.Header().Set("Content-Security-Policy", "frame-ancestors 'none'; object-src 'none'")
	origin := r.Header.Get("Origin")
	if r.Host != s.host || (origin != "" && origin != "http://"+s.host) {
		http.Error(w, "Forbidden", 403)
		return
	}
	if r.Method == "GET" {
		name, mime := "", ""
		switch r.URL.Path {
		case "/":
			name, mime = "UI/index.html", "text/html; charset=utf-8"
		case "/app.js":
			name, mime = "UI/app.js", "application/javascript"
		case "/style.css":
			name, mime = "UI/style.css", "text/css"
		case "/bridge.js":
			name, mime = "portable.js", "application/javascript"
		default:
			http.NotFound(w, r)
			return
		}
		b, _ := assets.ReadFile("Resources/" + name)
		w.Header().Set("Content-Type", mime)
		w.Write(b)
		return
	}
	if r.Method != "POST" || origin != "http://"+s.host ||
		subtle.ConstantTimeCompare([]byte(r.Header.Get("X-Twinpoint")), []byte(s.token)) != 1 {
		http.Error(w, "Forbidden", 403)
		return
	}
	s.mu.Lock()
	s.last = time.Now()
	current := s.active
	if current != nil && r.Header.Get("X-Session") == current.id && r.URL.Path == "/read" {
		current.polled = time.Now()
	}
	s.mu.Unlock()
	if r.URL.Path == "/events" || r.URL.Path == "/leave" || r.URL.Path == "/read" {
		if current == nil || r.Header.Get("X-Session") != current.id {
			http.Error(w, "Disconnected", 409)
			return
		}
	}
	r.Body = http.MaxBytesReader(w, r.Body, 65536)
	switch r.URL.Path {
	case "/pair", "/cancel-pair":
		s.mu.Lock()
		a := s.pending
		if a == nil || a.id != r.Header.Get("X-Attempt") {
			s.mu.Unlock()
			w.WriteHeader(204)
			return
		}
		if r.URL.Path == "/cancel-pair" {
			a.cancel()
			s.mu.Unlock()
			w.WriteHeader(204)
			return
		}
		code, expires := a.code, a.expires
		s.mu.Unlock()
		if code == "" {
			w.WriteHeader(204)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]any{"code": code, "expires": expires})
	case "/ping":
		w.WriteHeader(204)
	case "/quit":
		w.WriteHeader(204)
		s.close()
	case "/join":
		var req struct{ Name, Invite, Attempt string }
		if json.NewDecoder(r.Body).Decode(&req) != nil || len(req.Name) > 128 {
			http.Error(w, "Check your name and invite.", 400)
			return
		}
		req.Invite = strings.TrimSpace(req.Invite)
		inv, ok := parseInvite(req.Invite)
		online := strings.HasPrefix(req.Invite, direct.Prefix)
		if !ok && !online {
			http.Error(w, "Paste the complete private invite from the host.", 400)
			return
		}
		if current != nil {
			http.Error(w, "Another tab is connected.", 409)
			return
		}
		var conn net.Conn
		var err error
		var joining *attempt
		if online {
			if len(req.Attempt) != 32 || req.Attempt != r.Header.Get("X-Attempt") {
				http.Error(w, "Try joining again.", 400)
				return
			}
			ctx, cancel := context.WithCancel(r.Context())
			defer cancel()
			joining = &attempt{id: req.Attempt, cancel: cancel}
			s.mu.Lock()
			if s.pending != nil || s.active != nil {
				s.mu.Unlock()
				http.Error(w, "Another connection is in progress.", 409)
				return
			}
			s.pending = joining
			s.mu.Unlock()
			defer func() {
				s.mu.Lock()
				if s.pending == joining {
					s.pending = nil
				}
				s.mu.Unlock()
			}()
			conn, inv, err = s.pair(ctx, joining, req.Invite)
			if err != nil {
				http.Error(w, err.Error(), 502)
				return
			}
			if ctx.Err() != nil {
				conn.Close()
				return
			}
		} else {
			conn, err = inv.dial(r.Context())
			if err != nil {
				http.Error(w, "Check the invite, network, and host address.", 502)
				return
			}
		}
		sid := make([]byte, 18)
		if _, err = rand.Read(sid); err != nil {
			conn.Close()
			http.Error(w, "Could not connect.", 500)
			return
		}
		p := &peer{conn: conn, id: base64.RawURLEncoding.EncodeToString(sid), incoming: make(chan []byte, 128), polled: time.Now()}
		s.mu.Lock()
		if s.active != nil || s.pending != joining || r.Context().Err() != nil {
			s.mu.Unlock()
			conn.Close()
			http.Error(w, "Already connected.", 409)
			return
		}
		s.active = p
		s.mu.Unlock()
		if req.Name == "" {
			req.Name = "Guest"
		}
		hello, _ := json.Marshal(map[string]any{"t": "hello", "v": 1, "name": req.Name, "secret": inv.secret})
		if p.send(hello) != nil {
			s.disconnect(p)
			http.Error(w, "Handshake failed.", 502)
			return
		}
		go s.listen(p)
		w.Header().Set("Content-Type", "text/plain")
		fmt.Fprint(w, p.id)
	case "/leave":
		s.disconnect(current)
		w.WriteHeader(204)
	case "/read":
		// One complete HTTP response per batch. Browser streaming decoders
		// may otherwise buffer the final message on a quiet connection.
		var first []byte
		select {
		case <-r.Context().Done():
			return
		case first = <-current.incoming:
		}
		if first == nil {
			http.Error(w, "Disconnected", 409)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		batch := []json.RawMessage{first}
		for len(current.incoming) > 0 && len(batch) < 48 {
			if b := <-current.incoming; b != nil {
				batch = append(batch, b)
			}
		}
		if json.NewEncoder(w).Encode(batch) != nil {
			s.disconnect(current)
		}
	case "/events":
		var batch []json.RawMessage
		if json.NewDecoder(r.Body).Decode(&batch) != nil || len(batch) > 128 {
			http.Error(w, "Bad event batch", 400)
			return
		}
		for _, packet := range batch {
			if current.send(packet) != nil {
				current.conn.Close()
				http.Error(w, "Disconnected", 409)
				return
			}
		}
		w.WriteHeader(204)
	default:
		http.NotFound(w, r)
	}
}

func main() {
	manual := flag.Bool("no-open", false, "Print the private local address without opening a browser")
	flag.Parse()
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		fmt.Println(err)
		return
	}
	key := make([]byte, 24)
	if _, err = rand.Read(key); err != nil {
		l.Close()
		return
	}
	s := &portal{host: l.Addr().String(), token: base64.RawURLEncoding.EncodeToString(key), last: time.Now(), shutdown: make(chan struct{})}
	server := &http.Server{Handler: s, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 16 * 1024}
	go func() { server.Serve(l); s.close() }()
	url := "http://" + s.host + "/#" + s.token
	fmt.Println(url)
	fmt.Println("Twinpoint guest is running. Keep this window open. The address above is private to this computer.")
	if !*manual {
		var cmd *exec.Cmd
		switch runtime.GOOS {
		case "darwin":
			cmd = exec.Command("open", url)
		case "windows":
			cmd = exec.Command("rundll32.exe", "url.dll,FileProtocolHandler", url)
		default:
			cmd = exec.Command("xdg-open", url)
		}
		if err := cmd.Start(); err == nil {
			go cmd.Wait()
		}
	}
	ticker := time.NewTicker(10 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-s.shutdown:
			server.Close()
			return
		case <-ticker.C:
			s.mu.Lock()
			if s.active != nil && time.Since(s.active.polled) > 30*time.Second {
				s.active.conn.Close()
				s.active = nil
			}
			idle := s.active == nil && s.pending == nil && time.Since(s.last) > 3*time.Minute
			s.mu.Unlock()
			if idle {
				s.close()
			}
		}
	}
}
