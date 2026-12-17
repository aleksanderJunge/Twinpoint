// The Mac app starts one short-lived link helper per peer. Control messages
// travel on private inherited pipes. The peer has no way to choose a local
// service, a port, a command, or any of the UI messages below.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/aleksanderJunge/Twinpoint/internal/direct"
)

type instruction struct {
	Op, Pin, Secret, Code string
	Port                  uint16
	IPv6                  bool
}
type notice struct {
	T       string `json:"t"`
	Code    string `json:"code,omitempty"`
	Port    int    `json:"port,omitempty"`
	Pin     string `json:"pin,omitempty"`
	Secret  string `json:"secret,omitempty"`
	Reason  string `json:"reason,omitempty"`
	Expires int64  `json:"expires,omitempty"`
}

func report(msg notice) {
	if json.NewEncoder(os.Stdout).Encode(msg) != nil {
		os.Exit(0)
	}
}
func reason(err error) string {
	for _, e := range []error{direct.ErrInvite, direct.ErrExpired, direct.ErrRoute, direct.ErrIPv6, direct.ErrDiscovery, direct.ErrAuth, direct.ErrReply} {
		if errors.Is(err, e) {
			return e.Error()
		}
	}
	return "The direct connection ended. Try a new invite."
}
func pipe(ctx context.Context, a, b net.Conn) {
	done := make(chan struct{}, 2)
	copyTo := func(dst, src net.Conn) { _, _ = io.Copy(dst, src); done <- struct{}{} }
	go copyTo(a, b)
	go copyTo(b, a)
	select {
	case <-ctx.Done():
	case <-done:
	}
}
func run(ctx context.Context, cmd instruction, input <-chan instruction) error {
	dialer := net.Dialer{Timeout: 5 * time.Second}
	switch cmd.Op {
	case "offer":
		if cmd.Port < 1024 {
			return direct.ErrInvite
		}
		o, err := direct.NewOffer(ctx, direct.Keys{Pin: cmd.Pin, Secret: cmd.Secret}, cmd.IPv6)
		if err != nil {
			return err
		}
		report(notice{T: "offer", Code: o.Code(), Expires: o.Expires()})
		go func() {
			for {
				select {
				case <-ctx.Done():
					return
				case reply := <-input:
					if reply.Op != "answer" {
						continue
					}
					if err := o.UseReply(strings.TrimSpace(reply.Code)); err != nil {
						report(notice{T: "mismatch", Reason: reason(err)})
					} else {
						report(notice{T: "checking"})
					}
				}
			}
		}()
		peer, err := o.Accept(ctx)
		if err != nil {
			return err
		}
		defer peer.Close()
		c, err := dialer.DialContext(ctx, "tcp4", "127.0.0.1:"+strconv.Itoa(int(cmd.Port)))
		if err != nil {
			return err
		}
		defer c.Close()
		report(notice{T: "linked"})
		pipe(ctx, c, peer)
		return nil
	case "join":
		peer, keys, err := direct.Connect(ctx, cmd.Code, func(code string, exp int64) {
			report(notice{T: "reply", Code: code, Expires: exp})
		})
		if err != nil {
			return err
		}
		defer peer.Close()
		l, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if err != nil {
			return err
		}
		defer l.Close()
		l.SetDeadline(time.Now().Add(8 * time.Second))
		stop := context.AfterFunc(ctx, func() { l.Close() })
		defer stop()
		report(notice{T: "local", Port: l.Addr().(*net.TCPAddr).Port, Pin: keys.Pin, Secret: keys.Secret})
		c, err := l.AcceptTCP()
		l.Close()
		if err != nil {
			return err
		}
		defer c.Close()
		pipe(ctx, c, peer)
		return nil
	default:
		return direct.ErrInvite
	}
}
func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	if len(os.Args) == 2 && os.Args[1] == "-check-network" {
		v4, v6 := direct.CheckNetwork(ctx)
		_ = json.NewEncoder(os.Stdout).Encode(map[string]bool{"ipv4": v4, "ipv6": v6})
		return
	}
	input := make(chan instruction, 2)
	go func() {
		defer cancel()
		scanner := bufio.NewScanner(os.Stdin)
		scanner.Buffer(make([]byte, 2048), 2048)
		for scanner.Scan() {
			var cmd instruction
			if json.Unmarshal(scanner.Bytes(), &cmd) != nil {
				return
			}
			select {
			case input <- cmd:
			case <-ctx.Done():
				return
			}
		}
	}()
	select {
	case <-ctx.Done():
		return
	case cmd := <-input:
		if err := run(ctx, cmd, input); err != nil && ctx.Err() == nil {
			report(notice{T: "failure", Reason: reason(err)})
		}
	}
}
