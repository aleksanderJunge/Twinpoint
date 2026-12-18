# Direct Internet rooms

For the native window app, use [the 0.4 connection instructions](windows.md#connect-two-macs). Its **Share → Internet** option uses the same underlying transport described here. The screens and instructions below describe the 0.3 client. Use the same version on both Macs.

Each guest connects to the host Mac. The host distributes the board, renders the shared window or VM once, and checks every participant's actions. Guests do not route traffic for each other. The room stops when the host leaves.

## Pair two computers

Use Twinpoint 0.3 at both ends. On the Mac, select **Host → Internet**. Choose **Direct · Automatic** and open the room. Send a private invitation to one person. It is valid for up to five minutes. The guest pastes it into Twinpoint’s **Join** box.

![The host sends an invite and may paste a reply from the guest](invite.png)

The guest first tries to reach the host directly. If a router filters incoming traffic, the guest sees **Copy reply**. Send the reply privately to the host. The host pastes it into the open invite window and clicks **Connect**. The two machines now send small packets to each other so both routers can see outbound traffic. Keep both apps open.

Once connected, compare the six-digit code through a channel you trust. The host must click **Admit** before the guest sees the room. The display name is chosen by the guest. A code identifies a connection request and cannot establish a person's real identity on its own. For each additional person, click **Invite → Create new invite**.

## Choosing a route

| Mode | Network traffic | Best fit |
| --- | --- | --- |
| Local | Direct TLS over TCP on a selected private IPv4 address. No discovery requests. | Two devices on a LAN or an existing private route. |
| Internet · Automatic | Public IPv4 address discovery using Cloudflare STUN, plus native public IPv6 where available. Encrypted QUIC over direct UDP. | Two homes using ordinary internet connections. |
| Internet · IPv6 only | Direct IPv6 UDP. No DNS or STUN required by the pairing flow. | Both computers have public IPv6 and permit the required UDP traffic. |

Cloudflare [documents its public STUN address](https://developers.cloudflare.com/realtime/turn/) and [availability](https://developers.cloudflare.com/realtime/turn/faq/). Twinpoint uses STUN binding requests solely for address discovery. There is no app account, hosted signaling backend, UPnP, automatic router configuration, TURN service or traffic relay. Your private chat carries the pairing messages.

## What leaves a device?

- The lookup service sees the IPv4 source address, UDP port and timing. It receives transaction IDs, never invitations, TLS secrets, names, clicks or window pixels.
- The host's invite contains public addresses, a time limit, a one-use secret and two certificate fingerprints. The guest's optional reply contains its public endpoints and an authentication tag bound to this invitation. Both peers learn network addresses. Handle both codes privately.
- Each room uses a fresh TLS identity and admission secret. The Internet helper has its own per-invite QUIC certificate. It forwards a single encrypted byte stream to the loopback room endpoint chosen by the Mac. Only the host app decides who gets admitted, which surface is visible and who can interact with it.
- The Linux VM itself still has no network adapter. Direct networking happens outside the VM. The host sees each guest's room input. Every admitted participant sees the shared surface. Use trusted participants and avoid sensitive content.

## When it doesn’t connect

1. **Same Wi-Fi** — use Local. Some routers drop traffic sent back to their own public address.
2. **No public address** — check internet connectivity. IPv4 discovery uses outbound UDP to `stun.cloudflare.com:3478`. IPv6 only needs a usable global IPv6 route on both ends.
3. **Missing or rejected reply** — use the exact current invite and the reply it generated. A replacement invalidates the previous invitation. The clock on each computer should be reasonably accurate.
4. **Still waiting after a reply** — both peers need compatible UDP paths. A firewall, a router or a carrier that assigns different ports for different destinations can prevent this. Try a different connection on one side and make a fresh invitation. Do not disable your firewall or expose the local room listener to the public internet.
5. **Network changed mid-session** — if the connection ends, use a new invitation. This prototype does not migrate sessions between networks.

## Implementation and coverage

The Go package in [internal/direct](../internal/direct) uses [Pion STUN](https://pkg.go.dev/github.com/pion/stun/v3) and [quic-go](https://quic-go.net/docs/quic/transport/). It uses a compact Twinpoint pairing protocol. Both peers need Twinpoint. The protocol has no ICE, WebRTC or third-party signaling dependency.

Discovery and direct checks reuse the same UDP socket. Lookups accept only replies from a queried endpoint with the expected transaction ID. The invite parser accepts at most one public IPv4 and one public IPv6 endpoint with a port of at least 1024. Separate HMAC-SHA256 tags bind the reply, reachability checks and a TLS exporter proof to this invite. A successful check leads to a QUIC handshake with a pinned certificate. The server also verifies the invitation holder's proof inside the encrypted stream before opening the room connection. The existing independently pinned TLS room protocol runs inside that stream. Once a peer connects, discovery and connection setup stop.

The local test suite exercises IPv4 and IPv6 sockets, a simulated pair of filtering routers, blocked traffic, cancellation, expired and malformed tickets, cryptographic checks, large frames, the Mac and portable guest flows, approval and remote edits. The dedicated UI test binaries substitute only local UDP addresses and deliberately require the return code. Production rejects those addresses in Internet mode. Real IPv4 discovery succeeded on the development network. A connection back through the same router's public address timed out. Separate home networks and public IPv6 remain unverified.
