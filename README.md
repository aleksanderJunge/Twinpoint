# Twinpoint

Share individual Mac windows with a friend. Work in your own apps as usual. Their copies open beside their apps, each with a Dock icon and a small Twinpoint badge. You each have a pointer, and **either of you can share a window**.

**[Download Twinpoint 0.5.2 for Mac](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.2/Twinpoint-Mac.zip)** · [Release notes](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.5.2) · [User guide](docs/windows.md) · [Build and test](DEVELOPMENT.md)

![A guest window with the other person’s green pointer over the Window Lab sample](docs/native-window.png)

**Upgrading** — Quit the old app between sessions. Install the included copy on both Macs for click acknowledgments and smaller updates during typing. Earlier clients can still receive full images. Open the new copy and create a fresh invitation.

## Share with a friend

1. Open Twinpoint on both Macs. Joining, trying the built-in examples and view-only sharing need no window control permission.
2. Choose **Share** and create an invite. Send it privately. Your guest chooses **Join**. If they receive a reply code, have them send it back for you to paste into Twinpoint.
3. Compare the six digits before admitting your guest. **View Only** lets them point. **Allow Interaction** lets them change data and copy selected text in supported controls. If prompted, the owner enables **Twinpoint** in System Settings, then returns to the app. A separate Typing Check permission is unnecessary.
4. Choose the exact window in the macOS picker. Add more through the Twinpoint pointer menu. Guests see the windows you choose, including ones you add later.
5. To go the other way, the guest chooses **Share Window** in their connected panel. Only the inviter receives these windows. The guest controls the separate **Allow Interaction** and **Stop Sharing** buttons.

<img src="docs/sharing-back.png" alt="A guest sharing a window privately with the inviter" width="412">

Up to five guests can join. The inviter shares with everyone admitted. Each guest shares back privately with the inviter. Each Mac can publish up to six windows and receive up to six at once. Only invite people you trust. Revoke access from the pointer menu at any time.

**Working in the background** — Click a field in your active copy and type. Many controls can respond even when another app covers the original. Raw pointer gestures need a clear path. Secure fields, system prompts and some custom or browser-based editors cannot be controlled. [What works](docs/windows.md#background-windows)

**Reopening windows** — Closing the panel leaves the session running. Use the Dock, the pointer menu → **Show Twinpoint**, or **⌘0**. Closing a remote copy leaves the original open. Reopen it from the pointer menu.

### If you can see the pointer but clicks or typing fail

Open **Interaction Report** on both Macs, then try one click and type in a safe field. The report distinguishes events sent, refusals and confirmed changes without collecting what you typed. For a local check, choose **Permissions → Test in a Sample Window** on the Mac sharing the window. It checks a checkbox, selection, typing, dragging, a generated PDF and two web controls. This test is optional.

**App limits** — In Preview, select actual PDF text with the Text Selection tool. Type into search or an editable PDF form field. In web and Electron apps such as Signal, search and message editing can behave differently. [Read the troubleshooting guide](docs/windows.md#when-you-see-pointers-but-clicks-do-nothing).

## Try it on one Mac

Choose **Try on this Mac → Open Examples**. Edit a field, drag a slider or move the circle in a copy. Watch its original change. The examples use real AppKit windows, capture and a private encrypted connection on your Mac. They work without Accessibility access.

For a separate app, open **Examples/Window Lab.app** and use **Try on this Mac → Share Window**. Choose **End Session** when you finish.

## Connections and updates

The session runs directly between Macs. There is no account, server to operate, relay, microphone or audio stream. Automatic Internet pairing uses [Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/faq/) for address discovery. Some routers block direct UDP. [Network details](docs/internet.md)

Starting with 0.5.0, Twinpoint automatically checks the latest stable GitHub release, verifies the signed feed and download, then installs **when you quit Twinpoint**. Ongoing sessions stay connected. Turn off **Install Updates on Quit** in the pointer menu to opt out of future automatic checks and downloads. [Updates and permissions](docs/windows.md#updates)

## Compatibility

Apple silicon and Intel, **macOS 15.2 or later**. This build is ad-hoc signed and lacks Apple notarization. macOS may block a download or require renewed control approval after an update. [Verify the checksums](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.2/SHA256SUMS.txt) or [build locally](DEVELOPMENT.md).

[Twinpoint 0.3](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0) remains available for the board, offline Linux desktop and Windows/Linux guests. [0.3 guide](docs/guide.md) · [0.5 test coverage](docs/windows.md#verification)
