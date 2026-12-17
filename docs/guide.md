# Twinpoint 0.2

Host a temporary room on a Mac and work with up to five guests. Everyone gets a colored cursor. The app has no voice call, microphone, system audio, account, cloud service or recording feature.

## Start with the virtual desk

Use the **full 0.2 host on Apple silicon and macOS 15.2 or later**. The lightweight Mac client can join virtual desks and host regular boards and Mac window shares. Older 0.1 clients lack the virtual input controls. Give guests the 0.2 builds.

1. Choose **Try two windows on this Mac** or **Open room**. A demo opens a local host and a guest named Sam. The host window has the green **Virtual desk** button.
2. On the host, choose **Virtual desk → Poster studio**. Linux starts inside the app. The same program appears for every admitted participant.
3. Each person can click a different field, select all with **⌘A** or **Ctrl+A**, and type. Each has a separate colored caret. Try moving the two size sliders at once, dragging the title and subtitle in the print, or changing the palette. The arrow tool interacts with the app. **Esc** releases keyboard input. Pen marks and pings stay on an overlay.
4. In the one-Mac demo you can type from either window. You have one physical keyboard, so type in each window in turn. To move both pointers simultaneously, work with the mouse in the host window while holding **Option** and pressing arrow keys to move Sam. Hold **Option + Space** while moving to drag. With two computers, each participant uses their own mouse and keyboard.
5. **Save poster** exports a PNG of the print. **Save PNG** in the other modes saves the guest display. Save before closing. The VM and its working files disappear when the desk or room closes. Sleep or a user switch can also close it. The board returns when you close just the desk.

### Other programs

- **Open a Tkinter app** loads a trusted, self-contained Python GUI file. Try [Swatches.py](../Examples/Swatches.py) from the host package. You can also drop that file onto the host board and confirm. Both users can edit names, adjust color channels and click the buttons. Up to 256 KiB, UTF-8, Python 3.12 with Tkinter and Pillow. Custom bindings, dialogs and keyboard shortcuts have limited support.
- **Linux windows** starts two independent text pads and a calculator. **Advanced → Open with X11 input** uses ordinary Linux input for a single Python script. Standard programs may use a single text focus within one process. Different windows work best in this mode. The native X11 key mapping is US English.
- **Share window** still shares a running Mac app with the original controls and restrictions. The VM cannot import an open Mac window, run .app files, or automatically turn an arbitrary single-user program into a multiuser program.

**Privacy.** Virtual desk uses two virtual CPUs and 1.25 GiB of RAM. There is no network adapter, host folder mount or shared clipboard inside Linux. The Mac handles room connections. There is no need for Mac Screen Recording or Accessibility access to interact with the VM. The host chooses the program. Every admitted person can see and operate it, including later arrivals. Use only trusted scripts and participants. Do not enter secrets. This is a prototype.

## Try the board on one Mac

1. Open **Twinpoint.app** on macOS 15.2 or later. Choose **Try two windows on this Mac**. The left window hosts and the other joins as Sam. This demo listens only on this Mac.
2. Focus the **host** window. Drag the yellow card with your mouse. At the same time, hold **Space** and use the **arrow keys** to move Sam’s purple card. Sam starts over that card. Release Space to drop it.
3. Move Sam to an empty part of the board and hold Space while moving to draw. You can also use the mouse in either window. End the demo from the exit icon in either window.

The demo uses the same encrypted room connection as a real session. The extra keyboard controls apply only to the demo and never type into shared apps.

## Invite someone

1. On the Mac, choose **Host**, enter a display name, and choose the local network or private VPN address your guest can reach. Click **Open room**. **This Mac only** restricts the session to the host computer.
2. Click **Invite → Copy private invite**. Send the entire invitation through a private channel. It works in Twinpoint’s Join box. It is not a website address.
3. **Mac guests** open the same app, choose **Join**, paste the invitation and click **Request to join**. **Windows and Linux guests** use the separate guest package below.
4. Compare the six-digit code with the person through a channel you trust. Names are chosen by participants. Click **Admit** only if the request is expected. A pending request expires after about 90 seconds.
5. The initials at the top open **People**. The host can remove a participant. Removing someone also invalidates the invite and cancels pending requests. **Replace invite** does the same without disconnecting current guests.
6. Use the exit icon to leave. Ending the host room disconnects everyone and discards the board. Keep the host awake and Twinpoint running while you work.

**No server rental is needed.** The host listens on one selected IPv4 address and an automatically chosen TCP port. The invite contains both. A shared Wi-Fi network, wired LAN or routed private VPN works if the two computers can reach each other. The prototype does not connect across unrelated home routers by itself. It has no internet relay, public room directory, or automatic port forwarding. Do not expose it to the public internet.

### Windows and Linux guests

Use the x86-64 package for your OS. Unzip it and run **Twinpoint-Guest.exe** on Windows or **./Twinpoint-Guest** on Linux. A terminal opens and a local page launches in your browser. If the tab doesn't open, copy the entire address printed in that terminal to a browser on the same computer. Keep the terminal open. Paste the host’s invitation into **Private invite** on that page, not into the browser address bar.

Only the local browser interface uses HTTP on 127.0.0.1. The guest program connects to the Mac over TLS. Keep the terminal’s local address private. After leaving, use **Quit guest app** on the join screen or close the terminal. The helper also exits after about three minutes without a connected session or browser heartbeat.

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
- The host operates the original app normally. The pointer in the preview is for collaboration. Guest button presses are a separate, optional feature.
- Choose **Stop sharing** in Twinpoint, use the Twinpoint cursor icon in the menu bar, or use the system sharing controls. The board returns. Resizing the selected window resets its ink and guest control. Only one window is shared at a time.

### Experimental guest button presses

The host can open **People → Allow presses** for one guest for 60 seconds. The host must explicitly confirm. The first attempt may trigger a macOS Accessibility prompt. If you choose to authorize it, return to People and grant the 60-second session again. Bring the original app to the front. The guest chooses the hand tool (**C**) and clicks a supported control.

This feature requests a standard Accessibility press on a button, checkbox or radio button. It verifies the selected process, window geometry, visibility, and control role. It avoids the top strip of the window. Custom canvases, menus, most web widgets, sheets and controls without standard accessibility roles may fail. There is no guest typing, raw mouse injection, arbitrary dragging in other apps, or second global macOS mouse. Board collaboration needs no Accessibility permission.

**Buttons can still send, delete or purchase things.** Grant access only to a trusted person while watching the shared window. Revoke it using the banner or the menu bar. A new share, disconnect, or timeout revokes the in-app grant. The [macOS Accessibility permission](https://support.apple.com/en-ie/guide/mac-help/mh43185/mac) is broader and persists separately. You can remove it in System Settings → Privacy & Security → Accessibility. Leave it off for ordinary collaboration.

## Privacy and troubleshooting

- The host creates an in-memory TLS 1.3 identity per room. Each invite carries the exact certificate fingerprint and a random join secret. Send it privately. Anyone who obtains it can request access until it is replaced or the room ends. No contact or identity service verifies names.
- The application does not automatically save the room or record the stream. A host can explicitly export a virtual desk snapshot. Recipients can still photograph or save what appears on their own screens. Clipboard managers may retain invites. Twinpoint clears its own copied invite on replacement or room end if the clipboard is unchanged.
- If joining fails, confirm both people have the current invite and that you selected the right interface. Try the refresh icon beside **Host on** and reopen the room if your address changed. Some networks isolate clients. Managed firewalls may prevent incoming connections. Review any [local network permission](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) prompt for the app. Do not disable the firewall.
- If a preview is blank, select a visible, unminimized, unprotected window. Protected content or child windows may be unavailable. The stream targets up to 12 frames per second and 1600 × 1100 pixels. A smaller source window can help slower connections.
- These are prototype builds. The Mac app is locally ad-hoc signed and has no Apple notarization. The portable packages are unsigned. A recipient’s OS may block downloaded binaries. Review the source and build locally, or use your organization’s approved software process.

## Verification and source

Tested on an Apple silicon Mac. The room tests covered simultaneous drags and ink, approval, invalid fingerprints and secrets, invite rotation, one slow receiver in a six-person room, simulated press authorization, and disconnection. The packaged demo was exercised using the Mac interface. A separate test used [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit) on the test’s own red and blue window and verified live changes, resize, and stop over loopback. The portable guest was tested against the Mac host through WebKit on macOS, including virtual pointer and keyboard forwarding and reconnects. A live local VM test exercised the poster and ordinary Swatches app, concurrent typing and dragging, button actions, seat validation, and PNG generation.

Separate physical computers, a live third-party window picked by a person, Accessibility presses against another app, Intel Macs, Windows, and Linux have not been exercised on their target hardware. The security design has not been independently audited.

The source package includes the Swift app, local interface, portable Go client, build scripts, and tests. See the [build instructions](../DEVELOPMENT.md).
