# Twinpoint 0.5.2 for Mac

Both people can share Mac windows in the same session. Each original stays on its owner’s Mac. A remote copy opens as a native window that you can arrange alongside your own apps. Each person has a separate pointer. There is no call, microphone or audio stream.

## First run

Quit any previous copy between sessions. Unzip the Mac package, move **Twinpoint.app** to a writable Applications folder and open it. Both people need macOS 15.2 or later. Closing the Twinpoint panel leaves a session running. Reopen it from the Dock, the pointer menu → **Show Twinpoint** or **⌘0** while Twinpoint is active.

This release has ad-hoc signatures and no Apple notarization. macOS may block a downloaded copy. [Checksums](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.2/SHA256SUMS.txt) and the [source archive](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.2/Twinpoint-Source.zip) accompany the Mac package. Leave your system security settings in place.

Twinpoint opens directly to **Share** and **Join**. There is no startup request for window control. Join, share view only or try the built-in examples without enabling control. The person sharing a window decides who can operate it.

- **Window control** uses the [macOS system request](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions). Choose **Allow Interaction** for a trusted person, or open **Permissions** to set it up first. In System Settings → Privacy & Security, enable **Twinpoint** under Accessibility or the control pane named in Twinpoint. Return to the app. A separate **Twinpoint Typing Check** entry is for a developer tool. Leave it off.
- **Window control verified** means Twinpoint checked access and received a test movement in its own window. **Standard controls only** means fields and buttons may work while some drags and scrolling are unavailable. If **Permissions → Allow Pointer** appears, use it to request the missing pointer access. This step is optional. Twinpoint never starts a second permission prompt automatically.
- **If the switch is on but access is off**, quit between sessions with ⌘Q and reopen the same copy. macOS can [tie permission to a previous ad-hoc build](https://developer.apple.com/forums/thread/739988). Open **Permissions → The switch is on but access is still off → Show Twinpoint in Finder**. In System Settings, remove only the old Twinpoint entry with − and add the current copy. Return to Twinpoint.
- **Local Network** is requested by [macOS when needed](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). Choose Allow for same-network sessions. If previously denied, use **System Settings → Privacy & Security → Local Network**, then start a fresh connection. “Local Network is working” appears after a real local connection.
- **Window sharing** happens later. [The system picker](https://developer.apple.com/videos/play/wwdc2023/10053/?time=629) asks you to choose each window. There is no need to enable full-screen recording.

## Updates

**Using this build** — Install 0.5.2 on both Macs to enable the click ring and smaller picture updates. Older viewers receive full pictures. A 0.4 peer can still join a one-way session. Both peers need 0.5 or newer for sharing back.

**Starting in 0.5** — Twinpoint uses [Sparkle](https://sparkle-project.org/documentation/) to check the latest stable GitHub release when due, about every six hours while running. Twinpoint checks the signed feed, bundle identity, version, build and download address. The update ZIP must pass signature verification before extraction. Only the app is updated. The example and guide stay where you put them.

When the menu says **Verified · Installs on Quit**, finish your session and quit the main Twinpoint app with ⌘Q. The app stays running if you close its window or quit only a document viewer. If macOS needs permission to replace the app, it may ask you. An update can require renewed window control permission.

Use **Check for Updates** on demand. Turn off **Install Updates on Quit** to disable future automatic checks and downloads. A previously staged update will still install on quit. An earlier opt-out carries over. GitHub receives normal download information such as the IP address. Twinpoint sends no names, invites, text or window content to the update service.

## Try both roles on one Mac

To check this build’s actual ability to control another app, enable window control and choose **Permissions → Test in a Sample Window**. Twinpoint starts a bundled temporary app. The app independently reports whether a checkbox changed, text was selected and replaced, a drag finished, PDF text became selected and two offline web fields saw edits. Do not move or cover the sample during the test. It closes itself. No invite or shared document is needed.

1. Choose **Try on this Mac → Open Examples**. This starts a private loopback session. Only two disposable example originals and their two live copies participate. It does not require a network connection, an invitation or Accessibility permission.
2. Drag the slider or the green circle in a copy. The corresponding original changes. Click a field, press **⌘A** and type. Change the other original directly and watch the update arrive in its copy.
3. Minimise a copy. Reopen it from **Open windows** in the pointer menu. Close a copy with **⌘W**. Its original stays open. Closing an original removes its copy.
4. Choose **End Session** in the menu bar. The examples and their changes are temporary.

To check interaction with another process, open **Examples/Window Lab.app** from the package. Press **⌘N** to create another document. In Twinpoint, choose **Try on this Mac → Share Window**. Select one Window Lab document in the system picker, then choose **Share Another Window** from the menu bar to add the second. If needed, use **Local copy → Allow Interaction** in the Twinpoint menu. Host permission is needed for this trial with a separate app. Move the copies aside to see the original windows.

## Connect two Macs

1. On the host choose **Share**, enter a display name and select the connection. **Local** uses a private IPv4 address on a common network. Choose **Internet** for different homes. **Internet · IPv6 only** is for two Macs with public IPv6 and compatible firewalls.
2. Click **Create Invite → Copy Invite**. Send it privately to one guest. An invite is single-use. Internet invitations expire after five minutes. You can choose **Share Window** now or after admission.
3. On the second Mac choose **Join**, enter your display name and paste the whole invite into Twinpoint. Click **Join**. If **Copy Reply** appears, send the reply back to the host and keep Twinpoint open. The host pastes it in **Guest reply** and clicks **Connect**.
4. Compare the six digits with the person you invited over a trusted channel. A name is supplied by the guest. Decline unexpected requests or codes that differ. A pending request times out after about 90 seconds.
5. Choose **View Only** for pointers or **Allow Interaction** for supported controls. The second option allows this person to change data and copy selected text in all the windows you share during this session, including later additions. The permission lasts until you revoke it, remove the guest or end the session. If macOS asks for permission, return to the panel. Twinpoint continues your choice for up to 90 seconds if the request, person and shared windows are unchanged. Cancel to leave interaction off.
6. Select one window using the macOS sharing picker. After setup, stay in the original app. Use the pointer icon in the menu bar to add windows, admit more people or stop sharing. Use a fresh invite for each guest. Up to five guests and six simultaneous windows are supported.

**Internet privacy.** The host sends room data directly to each guest over encrypted connections. Both peers learn each other’s network addresses. Automatic mode uses [Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/faq/) to discover the public IPv4 address and port. Only discovery packets go there. IPv6-only mode skips the lookup. The invitation and optional reply are transferred through your private chat. There is no server to operate, automatic port forwarding or relay fallback.

**If a connection fails**, use Local on the same Wi-Fi, check both clocks, verify that both Macs use 0.5 or later and replace the invitation. Avoid isolated guest Wi-Fi. On different networks, a router or carrier may block direct UDP or assign incompatible ports. Try a different connection on one side, such as a hotspot. Keep firewalls enabled. Network changes during a session may require reconnecting.

## Share back

1. On the guest Mac, bring up Twinpoint from the Dock or press **⌘0** in a remote copy. Choose **Share Window** and pick a local app window. You can keep using the inviter’s windows at the same time.
2. **Only the inviter receives your windows**. Other guests cannot see them. They start in view-only mode. Choose **Allow Interaction** if you trust the inviter to use controls and edit or copy text. Each direction has its own grant. Check sharing permissions on the Mac that owns the original.
3. Choose **Share Another** to add a document or use the pointer menu to stop one window. **Stop Sharing** closes all your outgoing copies and revokes the inviter’s control of them. It leaves the session connected. **Leave Session** disconnects you.

The inviter can reopen incoming windows in the pointer menu under the sender’s name. Each Mac can publish six windows and receive six windows. In groups the inviter’s windows are visible to every admitted guest. Individual guest windows are private to that guest and the inviter.

## Interacting with a window

**Window owner.** Work in the original window normally. Your pointer appears on the guests’ copies when it is over a visible part of a shared window. Guest pointers are click-through overlays. Granting interaction does not hand over your system mouse. A standard macOS app can still have a single selection or keyboard focus. Use different controls or different documents for simultaneous editing.

**Viewer.** Move, resize, minimise and zoom copies locally. A resize scales the picture on your Mac. The source application and its executable files stay on the host.

### Dock icons

Each open window in a two-Mac session has its own viewer in the guest’s Dock. The host sends a small copy of the selected app’s icon. The guest adds the Twinpoint mark in the lower-right corner. A generic window icon appears when artwork is missing or the host uses an older build. Two documents from the same app can have matching icons. Right-click either icon to see its document title. Use the badge to distinguish remote copies from local apps. The host supplies the artwork, so an icon alone cannot verify identity.

Click a Dock icon to focus or restore a copy. **⌘W** closes that copy and removes its running viewer. Reopen it from **Open windows** in the pointer menu. **⌘0** returns to the session window. Quitting a viewer leaves the session open. Quitting the main Twinpoint app ends it. The one-Mac trial keeps all examples in one process. If a viewer cannot launch, Twinpoint can display a regular in-app window instead.

### Background windows

- **Viewer** — A plain left click on an exposed, interactive copy can both activate it and act on the host. Moving over an exposed copy and scrolling can work without first switching apps. Keyboard input goes only to the active copy. Covered points and modified activation clicks do not click through.
- **Owner** — Supported buttons, fields, sliders, scrollbars and some web controls can accept actions through macOS Accessibility while another app is in front. The exact window and control must still be identifiable. This includes some controls covered by another document of the same app. The original must stay on screen and unminimised. An ambiguous target, sheet or protected field blocks interaction.
- **Pointer gestures** — A visible part of an inactive app’s main window can receive a window-addressed gesture when no other document of that app has focus. Every point of a drag must be exposed. Some apps ignore inactive clicks. In that case click the original once on the host, then retry. Twinpoint never uses a global click or activates another app to force delivery.

| Action | How it works |
| --- | --- |
| Point | Move your mouse over the guest window. View-only guests can also point. |
| Click | Press a button, checkbox, radio control, link or custom view that supports a press. A brief green ring in the viewer means the other Mac accepted the click. Check the app for the result. |
| Edit | Click the field, drag to select text or double-click a word. Try **⌘A**, left and right arrows, Shift with arrows, Delete, Unicode text and Return in multiline fields. |
| Copy and paste | **⌘C** requests your current selection in a supported field or a confirmed PDF selection. **⌘V** sends plain text to the selected field. Transfers are limited to 4 KB. The two clipboards are otherwise separate. |
| Drag | Slider changes are continuous. Supported canvas gestures apply when released. Keep the gesture inside one control with the drag path clear. |
| Scroll | Use a wheel or trackpad for vertical scrolling. Mac apps vary in the scroll controls they expose. |
| Right-click | Opens a local menu with editing and display options. **Toggle Original Title Bar** hides or restores the top strip. It starts visible so you can reach search fields. |
| Cancel | **Esc** clears the current interaction. Switching windows cancels unfinished gestures. |

**Typing.** Click the field in the active copy. Twinpoint sends text and supported edits to that particular field. If a browser needs a moment to show a selection, Twinpoint briefly holds the following copy or typing commands in order. If someone else changes the field, click it again before continuing. Check the result before retrying an unconfirmed edit.

**Picture updates.** Both Macs can send only the rows that changed during a small edit. A new viewer, a resize or a gap in delivery gets a complete picture. On a slow connection, Twinpoint skips older pictures to keep the latest one available. The owner’s **Interaction Report** shows total images, partial updates, picture bytes sent and combined drag samples.

**Window control** is needed on each Mac whose windows the other person can operate. macOS grants access to the app, and the window owner separately grants access to a viewer. Choose **View Only** to keep a guest’s interaction off. You can change this under their name later. See [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

Input is restricted to the confirmed window and supported controls. Keep originals visible and unminimised. Some standard controls can work in a background window. If a control refuses input, bring the original forward, close sheets and move overlapping documents apart. Two same-app windows with identical bounds can be ambiguous. Moving one a little can help. Window controls, menus, dialogs, known secure fields and some sensitive apps are excluded. In the protected upper strip or a toolbar, only a verified editable control can receive text input. Custom editors, cross-process browser views, games and protected content may only support viewing. Precise pointer routing uses a non-public CoreGraphics coordinate function that may change with macOS. If unavailable, Twinpoint declines these gestures. App-wide shortcuts, files, secondary windows and system dialogs are outside the shared view.

### What can vary by app

| Window | What to try |
| --- | --- |
| Native text editors | Click an ordinary field, double-click a word or drag in a selectable text view. Read-only text may allow selection. Secure fields are blocked. |
| Signal, other Electron apps and websites | Try search, then the editor. The controls can use different technology even within one app. Some custom message composers ignore Accessibility edits. Ask the owner to click the intended field once if it needs focus. Check the draft before sending anything. |
| Preview | For a PDF, choose **Tools → Text Selection** and keep the drag path exposed. Try a PDF with embedded text. An image or scan may have no selectable text. Type in search or an editable form field. |
| Custom canvases, games and protected windows | Buttons may work while a drag fails. Try the original visible and in front. Unsupported or protected controls can remain view only. |

### When you see pointers but clicks do nothing

1. On the Mac sharing the window, confirm **Allow Interaction** for the right person and open **Permissions**. The viewer needs no Accessibility permission to operate a window owned by someone else.
2. Open **Interaction Report** in both session panels. Try one checkbox, a drag and a few letters in a harmless field. Counts refresh while the report is open. Move the report away from the original so it does not cover the test area.
3. If **Clicks** or **Text commands** stay at zero on the viewer, check the copy is active, interactive and has a current picture. If they rise on the viewer but stay at zero on the owner, check the connection, update both Macs and reconnect. If they rise on both, read **Last refusal** on the owner. A **sent** event was passed to macOS. A **verified** change was read back from the selected control. Some controls offer no readback. Older versions may omit the result.
4. On the owner’s Mac, **Permissions → Test in a Sample Window** checks seven controls. It briefly opens a temporary window and uses Twinpoint’s permission. Compare its results with **Examples/Window Lab.app** through the normal picker. If one app or editor still fails, check its row above.

**Copy Report** puts a short diagnostic summary on your clipboard. It omits names, titles, text, mouse positions and network addresses. It stays local until you choose to share it. Include the app name and which safe action failed separately when reporting a bug. The counters are discarded when the session ends.

## Stop or change access

Use the Twinpoint pointer icon on the Mac sharing the window. The inviter also manages admission and removal.

- **Guest name → Revoke Interaction** changes that person to view only. **Revoke All Interaction** does this for everyone.
- **Guest name → Remove from Session** disconnects a guest.
- Under **Stop sharing**, select a document to stop just that stream. **Stop Sharing All Windows** leaves participants connected. Their existing permissions apply when you share again.
- **End Session** stops all streams, closes the guests’ copies and revokes the session permissions. Host documents stay open. Guests can choose **Leave Session** independently. Sleep and user switching also end the session.

Only share non-sensitive content with people you trust. Every admitted guest sees all windows selected by the inviter. Only the inviter receives windows selected by individual guests. Switching tabs or files in a shared window can expose new content. Changes made during a session persist in the host app. A person with interaction access may activate a control that sends information, changes data or starts a purchase. Recipients can keep what appears on their own screens. Twinpoint does not record a session or synchronise clipboards.

## Verification

On Apple silicon, separate owner, guest and viewer processes exchanged pictures and commands over a direct encrypted loopback link. The tests ran again with simulated delay, jitter and packet loss. They exercised hidden AppKit and WebKit controls, including text selection, spaces, emoji, click acknowledgments, rejected password edits and revocation. The viewer’s key-window status was simulated. A PDFKit test checked event coordinates, selection and copy without posting events to the desktop.

A real system permission dialog, a live window picked from another app, keyboard focus on a visible desktop, two physical Macs, Intel execution, Signal and Preview still need separate verification. The sample checks help isolate which controls a particular Mac supports.

For the board, offline Linux desktop or Windows/Linux client, use [Twinpoint 0.3 on both ends](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0). Its invitations are separate from 0.4.
