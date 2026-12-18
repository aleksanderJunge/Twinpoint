# Twinpoint

Share a few Mac windows with someone. Keep using the originals as usual. Each shared window opens as its own native window on the guest’s Mac, with a separate pointer for each person. The session window stays open. Reopen it from the Dock, the pointer menu or **Window → Show Twinpoint** (⌘0).

**[Download Twinpoint 0.4.3 for Mac](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.4.3/Twinpoint-Mac.zip)** · [Release notes](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.4.3) · [User guide](docs/windows.md) · [Build and test](DEVELOPMENT.md)

![A single guest window with the host’s green pointer over the Window Lab sample](docs/native-window.png)

**Upgrading** — Install 0.4.3 on both Macs for the source app icons and expanded background interaction. Quit the old copy between sessions, open the new one, verify access and send a fresh invite. Guests on earlier 0.4 builds can still join.

**First launch** — For interactive hosting, request **Host control** and choose **Verify Access**. Twinpoint checks app control and pointer permission, then sends a test movement to its own panel. For connections on the same network, request Local Network access. Guests and people trying the examples can skip Accessibility. Choose **Continue**. [Setup and update controls](docs/windows.md#first-run)

## Try it on one Mac

<img src="docs/native-trial.png" alt="The local trial offers Open Examples or Share Window" width="412">

1. Unzip the package, open **Twinpoint.app** and choose **Try on this Mac → Open Examples**.
2. Two originals and their two live copies open. Edit a field, drag a slider or move the circle in a copy. Check its original. Try editing the other document directly.
3. Move or minimise a copy. Close it with **⌘W** and reopen it from the Twinpoint pointer icon in the menu bar. Choose **End Session** when you're done.

These disposable examples use real AppKit windows, capture and an encrypted loopback connection. They work without Accessibility access. For a separate app, open **Examples/Window Lab.app** and use **Try on this Mac → Share Window**.

## Share with a friend

<img src="docs/native-setup.png" alt="The small Share and Join panel" width="412">

Use **0.4 on both Macs**. Choose **Local** for the same Wi-Fi or **Internet** for different homes. Send your guest a private invitation. If they get a reply code, paste it back into Twinpoint. Compare the six digits before choosing **View Only** or **Allow Interaction**.

Choose an exact window in the macOS picker. Use **Share Another Window** from the menu bar to add more, including other documents from the same app. Up to five guests can join and up to six windows can be shared at once.

- The host keeps using the original apps. Each guest controls their own window layout, zoom and minimisation.
- Each open copy in a two-Mac session has a separate Dock icon. Look for the small Twinpoint badge in the lower-right corner. Click the icon to return to the document. Right-click for its title.
- Click an exposed guest window once to interact. Supported host controls can work while another app is in front. For a pointer gesture, keep its path clear and the original window selected in its app. [Background window limits](docs/windows.md#background-windows)
- Standard buttons, sliders, scrolling, editable fields and some canvas drags work when the source app supports them. Host Accessibility permission is required to interact with other apps. [What works and what stays local](docs/windows.md#interacting-with-a-window)
- Access lasts for the session and applies to windows you add later. Only admit people you trust. Use the menu bar to revoke interaction for one person or everyone, stop individual windows, or end the session.

The host runs the session directly. There is no account, voice call, hosted room or relay. Automatic Internet pairing uses [Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/faq/) for address discovery. Some routers block direct UDP. [Network details](docs/internet.md)

Twinpoint checks GitHub for a newer stable Mac release once a day while running. A menu bar arrow and a setup link appear when an update is available. You choose when to download and install it. Turn off **Automatically Check for Updates** in the pointer menu to skip the GitHub request.

## Compatibility

The app and Window Lab are universal binaries for **Apple silicon and Intel, macOS 15.2 or later**. This prototype is ad-hoc signed and lacks Apple notarization. macOS may block downloaded apps. [Verify the checksums](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.4.3/SHA256SUMS.txt) or [build locally](DEVELOPMENT.md).

The [0.3 release](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0) remains available for the board, offline Linux desktop and Windows/Linux guests. Use matching versions on all computers. [0.3 guide](docs/guide.md) · [0.4 test coverage](docs/windows.md#verification)
