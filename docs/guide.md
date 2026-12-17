# Twinpoint 0.3

Host a temporary room on a Mac and work with up to five guests. Everyone gets a colored cursor. The app has no voice call, microphone, system audio, account or recording feature. Use Internet for different homes, Local for the same home or the two-window demo for one Mac.

## Start with the virtual desk

Use the **full 0.3 host on Apple silicon and macOS 15.2 or later**. The lightweight Mac client can join virtual desks and host regular boards and Mac window shares. Use the 0.3 client on every computer for Internet invitations and Mac window control.

1. Choose **Try two windows on this Mac** or **Open room**. A demo opens a local host and a guest named Sam. The host window has the green **Virtual desk** button.
2. On the host, choose **Virtual desk → Poster studio**. Linux starts inside the app. The same program appears for every admitted participant.
3. Each person can click a different field, select all with **⌘A** or **Ctrl+A**, and type. Each has a separate colored caret. Try moving the two size sliders at once, dragging the title and subtitle in the print, or changing the palette. The arrow tool interacts with the app. **Esc** releases keyboard input. Pen marks and pings stay on an overlay.
4. In the one-Mac demo you can type from either window. You have one physical keyboard, so type in each window in turn. To move both pointers simultaneously, work with the mouse in the host window while holding **Option** and pressing arrow keys to move Sam. Hold **Option + Space** while moving to drag. With two computers, each participant uses their own mouse and keyboard.
5. **Save poster** exports a PNG of the print. **Save PNG** in the other modes saves the guest display. Save before closing. The VM and its working files disappear when the desk or room closes. Sleep or a user switch can also close it. The board returns when you close just the desk.

### Other programs

- **Open a Tkinter app** loads a trusted, self-contained Python GUI file. Try [Swatches.py](../Examples/Swatches.py) from the host package. You can also drop that file onto the host board and confirm. Both users can edit names, adjust color channels and click the buttons. Up to 256 KiB, UTF-8, Python 3.12 with Tkinter and Pillow. Custom bindings, dialogs and keyboard shortcuts have limited support.
- **Linux windows** starts two independent text pads and a calculator. **Advanced → Open with X11 input** uses ordinary Linux input for a single Python script. Standard programs may use a single text focus within one process. Different windows work best in this mode. The native X11 key mapping is US English.
- **Share window** shares one running Mac window. See [Control a Mac window](#control-a-mac-window) for the new options. The VM cannot import an open Mac window, run .app files, or automatically turn an arbitrary single-user program into a multiuser program.

**Privacy.** Virtual desk uses two virtual CPUs and 1.25 GiB of RAM. There is no network adapter, host folder mount or shared clipboard inside Linux. The Mac handles room connections. There is no need for Mac Screen Recording or Accessibility access to interact with the VM. The host chooses the program. Every admitted person can see and operate it, including later arrivals. Use only trusted scripts and participants. Do not enter secrets. This is a prototype.

## Try the board on one Mac

1. Open **Twinpoint.app** on macOS 15.2 or later. Choose **Try two windows on this Mac**. The left window hosts and the other joins as Sam. This demo listens only on this Mac.
2. Focus the **host** window. Drag the yellow card with your mouse. At the same time, hold **Space** and use the **arrow keys** to move Sam’s purple card. Sam starts over that card. Release Space to drop it.
3. Move Sam to an empty part of the board and hold Space while moving to draw. You can also use the mouse in either window. End the demo from the exit icon in either window.

The demo uses the same encrypted room connection as a real session. The extra keyboard controls apply only to the demo and never type into shared apps.

## Invite someone

### Two homes over the internet

1. On the host Mac, choose **Host → Internet**. Use **Direct · Automatic** for most networks. If both computers have public IPv6, **Direct · IPv6 only** skips address discovery. Choose **Open room**.
2. Copy the private invitation. Send it privately to one person. It includes public connection addresses and a one-time credential. It expires in five minutes.
3. The guest opens the Mac app or their Windows or Linux helper, selects **Join**, pastes the invite and selects **Request to join**. The invite belongs in Twinpoint. Keep the app open while pairing.
4. If **Copy reply** appears, the guest sends the reply back privately. The host clicks **Invite**, pastes it into **Paste guest reply** and clicks **Connect**. A reply works only with the invite that created it. If the verification code has appeared already, skip this step.
5. Compare the six digits over a trusted channel. Admit only the person you expected. Another guest needs a new invitation. **Cancel invite** closes an unused offer. **Replace invite** makes a new one. Existing guests stay connected.

Automatic mode tries direct UDP paths and uses Cloudflare STUN for IPv4 address discovery. STUN sees your public network address and port. Room data goes directly between each guest and the Mac. No account, server rental, port forwarding or VPN is required. The invite and reply reveal public addresses to their recipients. Keep them private.

**If you can’t connect**, check that both computers have accurate clocks and are using the latest invite. If you’re on the same Wi-Fi, choose Local. If the networks differ, try another network or phone hotspot and make a new invitation. A router or carrier that assigns different ports for different destinations can prevent a direct connection. Twinpoint never switches to a third-party relay. Leave your firewall enabled.

### Same network or existing private VPN

1. On the Mac, choose **Host → Local**, enter a display name, and choose the local network or private VPN address your guest can reach. Click **Open room**. **This Mac only** restricts the session to the host computer.
2. Click **Invite → Copy private invite**. Send the entire invitation through a private channel. It works in Twinpoint’s Join box. It is not a website address.
3. **Mac guests** open the same app, choose **Join**, paste the invitation and click **Request to join**. **Windows and Linux guests** use the separate guest package below.
4. Compare the six-digit code with the person through a channel you trust. Names are chosen by participants. Click **Admit** only if the request is expected. A pending request expires after about 90 seconds.
5. The initials at the top open **People**. The host can remove a participant. Removing someone also invalidates the invite and cancels pending requests. **Replace invite** does the same without disconnecting current guests.
6. Use the exit icon to leave. Ending the host room disconnects everyone and discards the board. Keep the host awake and Twinpoint running while you work.

In Local mode the host listens on one selected private IPv4 address and an automatically chosen TCP port. There are no STUN requests. Local invites are reusable until replaced or the room ends. Keep this listener private. Use the Internet option for separate homes.

### Windows and Linux guests

Use the x86-64 package for your OS. Unzip it and run **Twinpoint-Guest.exe** on Windows or **./Twinpoint-Guest** on Linux. A terminal opens and a local page launches in your browser. If the tab doesn't open, copy the entire address printed in that terminal to a browser on the same computer. Keep the terminal open. Paste the host’s invitation into **Private invite** on that page, not into the browser address bar.

Only the local browser interface uses HTTP on 127.0.0.1. The guest program connects to the Mac over pinned TLS. Internet rooms add a direct QUIC transport. Keep the terminal’s local address private. After leaving, use **Quit guest app** on the join screen or close the terminal. The helper also exits after about three minutes without a connected session or browser heartbeat.

## Use the board

| Control | Action |
| --- | --- |
| Pointer or **V** | Move a note or double-click it to edit or delete. Click empty space to ping. |
| Pen or **P** | Draw with your assigned color. Each person can undo their own last stroke. |
| Note or **N** | Click where the note belongs. Choose a color and add up to 160 characters. |
| Target or **L** | Place a temporary ring at the pointer. |
| **Esc** | Close a dialog or return to the pointer. |
| **…** on the host | Clear ink or reset the board after confirmation. |

People can move different notes simultaneously. A note has one drag owner at a time. The host releases abandoned drags. If someone edits a note while you have it open, reopen it to see the latest version. The room holds up to 60 notes and 450 strokes or roughly 16,000 ink points per surface.

## Share an open application

**Start with a harmless window.** Open the application on the host Mac first. Click **Share window**. Click an app in the tray or drag its icon onto the board. Alternatively, drop the running app’s .app icon from Finder onto Twinpoint or use **Choose any window**. Confirm the exact window in the [macOS system picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker).

Dragging an ordinary window by its title bar still moves it in macOS. Twinpoint uses app icons and a window picker. The application continues to run on the host. Its executable, files, and the list of other running apps are not shared.

- The selected window replaces the board temporarily. Every admitted participant, including someone who joins later, can see its contents. Changing tabs or documents inside that window can reveal new information.
- Everyone can point, ping, and draw over the view. These marks stay separate from the document. Keep the original app window in front and unobstructed to see guest markers over it on the host Mac. Annotations follow window coordinates and do not track scrolling content.
- The host operates the original app normally. Pointing and drawing work immediately. Native app control requires separate approval.
- Choose **Stop sharing** in Twinpoint, use the Twinpoint cursor icon in the menu bar, or use the system sharing controls. The board returns. Resizing the selected window resets its ink and guest control. Only one window is shared at a time.

### Control a Mac window

For a harmless test, open **Examples/Window Lab.app** from either Mac package. It is a standalone sample with two text fields, a slider, a checkbox, a draggable shape and a scroll area. It contains no networking. Share the lab through the macOS picker just as you would another program. You can test with a second computer or with **Try two windows on this Mac**.

1. The host chooses **Share window**, selects the running application, then confirms the exact window in the macOS picker. Keep the window unminimized. Close any sheets or popovers.
2. The host can choose **Use preview** to operate supported controls from their own Twinpoint window. This is separate from granting access to other people.
3. A guest can select **Request control**. The host chooses **Review**, or starts from **Give control** or **People**. Pick **Control window** for clicking, dragging, scrolling and text editing, or **Buttons only** for ordinary buttons, checkboxes and radio buttons.
4. Read the confirmation on the host Mac. macOS may require [Accessibility permission](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac). If you choose to grant it, return to Twinpoint and repeat the action. Only the host needs this permission. A guest request alone cannot grant control.
5. The guest uses the hand tool to interact. The arrow points, the pen annotates and the target pings. Click a supported field before typing. Standard editing actions include arrows, Backspace, Delete, Home, End and select-all with **⌘A** or **Ctrl+A**. Return inserts a newline in supported multiline fields. Press **Esc** to leave input mode. The physical host can still operate the original window.
6. Guest access expires after 60 seconds. **Revoke** in the room or menu bar stops it earlier. The guest can **Give back** control. **Stop input** disables the host preview. Stopping a share, changing its geometry, switching to another app or disconnecting the controlling guest also ends that guest’s access.

**Keep sensitive content out of the room.** A user with control can change data or activate a control that sends information or makes a purchase. Grant access only to a trusted person and watch the selected window. Keep unrelated apps and dialogs away from it. The selected app can open new windows or act on other data. The app retains its normal macOS permissions. Turn off macOS Accessibility permission for Twinpoint in System Settings → Privacy & Security → Accessibility when you no longer need it. The OS grant is broader than a 60-second Twinpoint grant.

**What works depends on the app.** Native controls must expose suitable macOS Accessibility elements. Dragging a slider changes it continuously. A supported canvas gesture applies on release and requires the original app to be frontmost and unobstructed. Keep gestures inside a single control. The top strip, toolbars, menus, dialogs, known secure fields and several sensitive apps are excluded. Twinpoint does not send arbitrary shortcuts or use the host clipboard for typing. Some custom interfaces, browsers, protected content and cross-process views may reject interaction. A Mac app may have one focus or selection. For truly independent text editing in supported apps, choose **Virtual desk**.

## Privacy and troubleshooting

- The host creates an in-memory TLS 1.3 identity per room. Each invite carries the exact certificate fingerprint and a random join secret. Send it privately. Anyone who obtains an active invite can request access. Internet invites are single-use and expire after five minutes. No contact or identity service verifies names.
- The application does not automatically save the room or record the stream. A host can explicitly export a virtual desk snapshot. Recipients can still photograph or save what appears on their own screens. Clipboard managers may retain invites. Twinpoint clears its own copied invite on replacement or room end if the clipboard is unchanged.
- If joining fails, confirm both people have the current invite and that you selected the right interface. Try the refresh icon beside **Host on** and reopen the room if your address changed. Some networks isolate clients. Managed firewalls may prevent incoming connections. Review any [local network permission](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) prompt for the app. Do not disable the firewall.
- If a preview is blank, select a visible, unminimized, unprotected window. Protected content or child windows may be unavailable. The stream targets up to 12 frames per second and 1600 × 1100 pixels. A smaller source window can help slower connections.
- These are prototype builds. The Mac app is locally ad-hoc signed and has no Apple notarization. The portable packages are unsigned. A recipient’s OS may block downloaded binaries. Review the source and build locally, or use your organization’s approved software process.

## Verification and source

Tested on an Apple silicon Mac. Local tests covered admission, certificate pinning, invite rotation, input isolation, rejected stale grants, simultaneous board interactions and a six-person room with one slow receiver. The virtual machine tests exercised two keyboards, simultaneous drags and image export. ScreenCaptureKit captured the test app’s own live window. A test adapter applied guest and host actions to its AppKit controls. The portable guest connected through WebKit on macOS. The Internet tests used local UDP, simulated filtering and the same encrypted stream and approval protocol as the release.

Real IPv4 discovery succeeded on the development network. Connecting two peers through that same router’s public address timed out. A physical two-home session, external Mac apps through Accessibility, public IPv6, Intel Macs and native Windows and Linux hardware remain unverified. The security design has not been independently audited.

The source package includes the Swift app, shared interface, Go client and network helper, VM source, examples, build scripts and tests. See the [build instructions](../DEVELOPMENT.md).
