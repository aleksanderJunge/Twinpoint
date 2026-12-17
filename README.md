# Twinpoint

Work together in one window with a cursor for each person. A Mac hosts the board, an optional Linux desktop or a selected Mac app. Up to five guests can join from home. No VPN, rented server, account or voice call is required.

**[Download the Mac host](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/Twinpoint-Host-Mac.zip)** · [All downloads](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0) · [User guide](docs/guide.md) · [Build and test](DEVELOPMENT.md)

![Two people adjusting separate text sizes on the same poster, with green and orange cursors labelled Host and Sam](docs/preview.png)

## Downloads

Use 0.3 on both computers for Internet rooms and interactive Mac windows.

| What you want to do | Platform | Twinpoint 0.3.0 |
| --- | --- | --- |
| Host a virtual desk, share a window or join a room | Apple silicon Mac, macOS 15.2+ | [Mac host with Linux included](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/Twinpoint-Host-Mac.zip) |
| Join any room, host a board or share a Mac window | Intel or Apple silicon Mac, macOS 15.2+ | [Lightweight Mac app](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/Twinpoint-Guest-Mac.zip) |
| Join using a local browser helper | Windows x64 | [Windows guest](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/Twinpoint-Guest-Windows-x64.zip) |
| Join using a local browser helper | Linux x64 | [Linux guest](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/Twinpoint-Guest-Linux-x64.zip) |

These are prototype builds. The Mac apps are ad-hoc signed and lack Apple notarization. The Windows and Linux guests are unsigned. Your operating system may block launch. [Check the SHA-256 hashes](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.3.0/SHA256SUMS.txt) or [build from source](DEVELOPMENT.md).

## Connect from two homes

1. The host chooses **Host → Internet → Direct · Automatic → Open room**. Copy the five-minute invite and send it to one guest in a private chat.
2. The guest chooses **Join**, pastes the invite and selects **Request to join**. If **Copy reply** appears, send that reply back to the host. Keep the guest window open.
3. The host pastes the reply in **Invite → Paste guest reply → Connect** if needed. Compare the six digits with the expected person before clicking **Admit**. Create a fresh invite for each guest.

![Twinpoint host setup with Internet and automatic direct routing selected](docs/internet.png)

The room uses a direct encrypted connection between each guest and the host. Automatic mode uses [Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/faq/) to discover public IPv4 mappings. The service sees the source IP and port. The peers see each other's addresses. **IPv6 only** skips external discovery. **Local** keeps the original private network flow.

Some home routers, carrier networks and firewalls prevent direct UDP connections. Twinpoint has no relay fallback. If both devices use the same Wi-Fi, choose **Local**. For different networks, try another connection such as a mobile hotspot. [How pairing works](docs/internet.md)

## Use a Mac window

Choose **Share window** and confirm the exact window in the macOS picker. Try the included [Window Lab example](docs/window-lab.png) in the Mac package’s **Examples** folder first.

- **Use preview** lets the host interact from Twinpoint.
- **Request control** asks the host for access. The host can also choose **Give control**.
- **Control window** allows supported clicks, drags, scrolling and text editing. **Buttons only** limits access to standard buttons, checkboxes and radio buttons. The host confirms the guest and the 60-second grant on the Mac. Use **Revoke** at any time.

![The host choosing between interactive window control and buttons only](docs/control.png)

macOS Accessibility permission is needed on the host for native window control. The selected app decides which controls it exposes. Canvas gestures need the original window in front and apply on release. Ordinary Mac apps may still share one keyboard focus. Only grant access to people you trust. [Controls and limitations](docs/guide.md#control-a-mac-window)

## Try simultaneous typing on one Mac

Unzip the full Mac host and open **Twinpoint.app**. Choose **Try two windows on this Mac → Virtual desk → Poster studio**. Edit the title in one window and the subtitle in the other. Hold **Option** and use the arrow keys to move Sam’s cursor while you use the mouse. Add **Space** to drag.

The virtual desk has no network adapter, shared clipboard or host directory. Poster studio and supported single-file Tkinter apps have independent input focus. Try dropping [Swatches.py](Examples/Swatches.py) onto the host board. **Save poster** before leaving. The virtual desk and its files disappear when you close it.

## Development

Read the [build and test instructions](DEVELOPMENT.md), [verification notes](docs/guide.md#verification-and-source) and [virtual desk guide](Virtual/README.md). The [component list](Virtual/COMPONENTS.md) and [package lock](Virtual/alpine.lock.json) identify the Linux guest inputs. See the notices for the [Go runtime](Resources/Go-LICENSE.txt) and [networking libraries](Resources/Network-Licenses.txt).
