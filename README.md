# Twinpoint

One Mac hosts a room for up to six people. Everyone gets a cursor. Move notes and draw together, point at a shared Mac window, or click, drag and type at the same time in a supported Linux app.

**[Download the Mac host](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/Twinpoint-Host-Mac.zip)** · [All downloads](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.2.0) · [User guide](docs/guide.md) · [Build and test](DEVELOPMENT.md)

![Two people adjusting separate text sizes on the same poster, with green and orange cursors labelled Host and Sam](docs/preview.png)

## Pick a download

| What you want to do | Platform | Twinpoint 0.2.0 |
| --- | --- | --- |
| Host a virtual desk, share a window or join a room | Apple silicon Mac, macOS 15.2+ | [Mac host with Linux included](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/Twinpoint-Host-Mac.zip) |
| Join any room, host a board or share a Mac window | Intel or Apple silicon Mac, macOS 15.2+ | [Lightweight Mac app](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/Twinpoint-Guest-Mac.zip) |
| Join a room using a local browser helper | Windows x64 | [Windows guest](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/Twinpoint-Guest-Windows-x64.zip) |
| Join a room using a local browser helper | Linux x64 | [Linux guest](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/Twinpoint-Guest-Linux-x64.zip) |

These are prototype builds. The Mac apps are ad-hoc signed and lack Apple notarization. The Windows and Linux guests are unsigned. Your operating system may block the download or launch. You can [check the SHA-256 hashes](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.2.0/SHA256SUMS.txt) or [build from source](DEVELOPMENT.md).

## Try it on one Mac

1. Unzip the Mac host and open **Twinpoint.app**. Choose **Try two windows on this Mac**.
2. In the host window, choose **Virtual desk → Poster studio**. Each window now has its own cursor in the same app.
3. Click the title in one window and the subtitle in the other. Try changing the size sliders, dragging the lettering and switching palettes. In the host window, hold **Option** and use the arrows to move Sam’s cursor. Add **Space** to drag while you use your mouse.
4. Choose **Save poster** before leaving. The virtual desk and its files disappear when you close it.

## Invite someone

Choose **Host**, select a reachable address and click **Open room**. Use **Invite → Copy private invite** and send it privately. The other person pastes it into **Join** in their guest app. Compare the six-digit code over a trusted channel before clicking **Admit**.

Use a trusted local network or private VPN. The host handles connections directly. Twinpoint needs no rented server, account, microphone or voice call. Keep the room off the public internet.

## What can you share?

- **Board** gives each person their own pointer and ink. People can move different notes at the same time.
- **Virtual desk** runs a temporary Linux VM without a network adapter or shared host folders. Poster studio and supported single-file Tkinter apps use separate input focus for each participant. Try dropping [Swatches.py](Examples/Swatches.py) onto the host board. Ordinary X11 programs may still share one text focus.
- **Share window** shows one selected macOS window. Participants can point and annotate. The host can separately approve limited button presses. Native Mac apps keep their usual keyboard and mouse behavior.

Use only trusted participants and scripts. Everyone admitted can see the shared surface. See the [privacy and troubleshooting guide](docs/guide.md#privacy-and-troubleshooting) for permissions and the [test notes](docs/guide.md#verification-and-source) for coverage and limitations.

## Development

Read the [build instructions](DEVELOPMENT.md) for the Swift host, Go guest and test suite. The [virtual desk guide](Virtual/README.md) explains the two input paths and how to rebuild the image. The [Alpine component list](Virtual/COMPONENTS.md) links each package to its build recipe. The [lock file](Virtual/alpine.lock.json) records the exact package hashes.
