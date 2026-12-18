# Twinpoint 0.5.0 for Mac

Both people can share Mac windows in the same session. Each original stays on its owner’s Mac. A remote copy opens as a native window that you can arrange alongside your own apps. Each person has a separate pointer. There is no call, microphone or audio stream.

## First run

Unzip **Twinpoint-Mac.zip** and open **Twinpoint.app** on a Mac running macOS 15.2 or later. For automatic installation, move the app into a writable Applications folder before opening it. The panel stays open through pairing and sharing. Closing or minimising it leaves the session running. Reopen it with the Dock icon, the pointer menu → **Show Twinpoint**, or **Window → Show Twinpoint** (⌘0) while Twinpoint is active. Copies you closed stay closed. The number beside the menu bar icon counts the shared windows.

This is a prototype with ad-hoc signatures and no Apple notarization. macOS may block a downloaded copy. You can check the [SHA-256 hashes](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.0/SHA256SUMS.txt) and [build from source](https://github.com/aleksanderJunge/Twinpoint/blob/v0.5.0/DEVELOPMENT.md). Leave your system security settings in place.

On the setup screen, choose the permissions you want to use, then **Continue**. Before a session, you can reopen **Permissions** from the pointer menu.

- **Window control** lets you give someone permission to interact with your windows. Choose **Request Access**. In System Settings → Privacy & Security, look for **Device Control and Data Access** on macOS 27.2 or **Accessibility** on earlier versions such as macOS 15. Come back to Twinpoint. The check runs automatically once the panel or sheet is active. Allow pointer access if prompted. To receive someone else’s windows or use the examples, you can skip control access.
- **Permissions verified** means Twinpoint saw both permissions and received its own test movement. This never clicks a shared app. It cannot guarantee that an individual third-party control is editable. Return to **Check Sharing Permissions** in the pointer menu during a session.
- **If the switch is on but access still fails**, fully quit with ⌘Q between sessions and reopen the same app. macOS can retain a grant tied to an earlier ad-hoc signature. If necessary, use **Show This Copy** in Twinpoint to select the current app in Finder. In the control pane, remove only the old Twinpoint entry with − and add the current copy. Return to Twinpoint and wait for verification.
- **Local Network** is for two Macs on the same Wi-Fi or Ethernet. Choose **Request Access** to trigger the [system permission request](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). Choose Allow if prompted. If you already answered, review **Open Settings**. Twinpoint shows a verified connection after a local session actually connects. You can skip this for Internet sessions.
- **Window sharing** happens later. [The system picker](https://developer.apple.com/videos/play/wwdc2023/10053/?time=629) asks you to choose each window. There is no need to enable full-screen recording.

## Updates

**Moving from 0.4** — Install the [0.5.0 Mac ZIP](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.0/Twinpoint-Mac.zip) manually once on both Macs. Quit the older app between sessions and open the new copy. A 0.4 peer can still join a one-way session. Both peers need 0.5 or newer for sharing back.

**Starting in 0.5** — After setup, Twinpoint uses [Sparkle](https://sparkle-project.org/documentation/) to check the latest stable GitHub release when due, about every six hours while running. Twinpoint checks the signed feed, bundle identity, version, build and download address. The update ZIP must pass signature verification before extraction. Only the app is updated. The example and guide stay where you put them.

When the menu says **Verified · Installs on Quit**, finish your session and quit the main Twinpoint app with ⌘Q. The app stays running if you close its window or quit only a document viewer. If macOS needs permission to replace the app, it may ask you. An update can require renewed window control permission.

Use **Check for Updates** on demand. Turn off **Install Updates on Quit** to disable future automatic checks and downloads. A previously staged update will still install on quit. An earlier opt-out carries over. GitHub receives normal download information such as the IP address. Twinpoint sends no names, invites, text or window content to the update service.

## Try both roles on one Mac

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
5. Choose **View Only** for pointers or **Allow Interaction** for supported controls. The second option allows this person to change data and copy selected text in all the windows you share during this session, including later additions. The permission lasts until you revoke it, remove the guest or end the session.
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
| Click | Press standard buttons, checkboxes, radio controls and some links. |
| Edit | Click an editable field. Try typing, selection, **⌘A**, arrows, Shift + arrows, Delete, Backspace or Return in a multiline field. |
| Copy and paste | **⌘C** requests the selected text of a supported editable field. **⌘V** sends plain text from the guest. The limit is 4 KiB. Both actions require interaction access. The host clipboard is untouched. |
| Drag | Slider changes are continuous. Supported canvas gestures apply when released. Keep the gesture inside one control with the drag path clear. |
| Scroll | Use a wheel or trackpad for vertical scrolling. Mac apps vary in the scroll controls they expose. |
| Right-click | Opens a local menu with editing and display options. **Toggle Original Title Bar** hides or restores the top strip. It starts visible so you can reach search fields. |
| Cancel | **Esc** clears the current interaction. Switching windows cancels unfinished gestures. |

**Typing.** Keep your copy active and click the input you want. Twinpoint sends text and supported edits, never global keyboard shortcuts. Some apps move the insertion point to the end. If a web form is slow to confirm a change, Twinpoint waits briefly. If you see an error, check the current text before trying again. Return adds a line only in supported multiline fields.

**Permissions and limits.** The Mac sharing each original needs control access to allow interaction with other apps. Review **Check Sharing Permissions** for the name of the control pane on your version of macOS. If you decide to allow Twinpoint, return and choose the action again. You can also admit with View Only and enable interaction later under the guest’s name. The OS permission is broader than the sharing session and stays in effect until you remove it. See [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

Input is restricted to the confirmed window and supported controls. Keep originals visible and unminimised. Some standard controls can work in a background window. If a control refuses input, bring the original forward, close sheets and move overlapping documents apart. Two same-app windows with identical bounds can be ambiguous. Moving one a little can help. Window controls, menus, dialogs, known secure fields and some sensitive apps are excluded. In the protected upper strip or a toolbar, only a verified editable control can receive text input. Custom editors, cross-process browser views, games and protected content may only support viewing. Precise pointer routing uses a non-public CoreGraphics coordinate function that may change with macOS. If unavailable, Twinpoint declines these gestures. App-wide shortcuts, files, secondary windows and system dialogs are outside the shared view.

### When you see pointers but clicks do nothing

1. Check the guest window title. **View only** allows pointing. On the host, open the pointer menu, choose the guest’s name and review **Allow Interaction**. Restricted apps stay view only.
2. Have the host click the original document, close any open dialog and expose the area you’re trying to use. Overlaps elsewhere in the window can stay in place. The guest’s message distinguishes focus, blocked points, ambiguous windows and permissions.
3. In the host’s pointer menu, open the guest’s name to see the number of points, events that passed Twinpoint’s checks and the most recent refusal message. These are per-session counters. A click can generate several events. Acceptance means the request passed Twinpoint’s checks. The app may still ignore it.
4. To distinguish an app limitation from an input problem, share the separate **Examples/Window Lab.app** through the picker and try its checkbox. If that works and a particular editor does not, the editor may expose limited macOS controls.

## Stop or change access

Use the Twinpoint pointer icon on the Mac sharing the window. The inviter also manages admission and removal.

- **Guest name → Revoke Interaction** changes that person to view only. **Revoke All Interaction** does this for everyone.
- **Guest name → Remove from Session** disconnects a guest.
- Under **Stop sharing**, select a document to stop just that stream. **Stop Sharing All Windows** leaves participants connected. Their existing permissions apply when you share again.
- **End Session** stops all streams, closes the guests’ copies and revokes the session permissions. Host documents stay open. Guests can choose **Leave Session** independently. Sleep and user switching also end the session.

Only share non-sensitive content with people you trust. Every admitted guest sees all windows selected by the inviter. Only the inviter receives windows selected by individual guests. Switching tabs or files in a shared window can expose new content. Changes made during a session persist in the host app. A person with interaction access may activate a control that sends information, changes data or starts a purchase. Recipients can keep what appears on their own screens. Twinpoint does not record a session or synchronise clipboards.

## Verification

The Mac integration checks run a separate Dock viewer, an authenticated loopback session, real window capture and real macOS Accessibility operations against a disposable document owned by the test host. They check native and multiline editing, a header search field, Unicode, a covered original, protected input, revocation and simultaneous sharing in opposite directions. The web fixture uses an offline in-process WebKit view and reads back the form values and input events. An optional second test uses a separately launched app with modern WKWebView and requires a specific macOS permission.

A local test cannot verify every third-party app or network. Custom browser controls may ignore Accessibility, and a protected view may remain read only. The release was built on Apple silicon. Intel execution and connections between two different home networks still need real-world testing.

For the board, offline Linux desktop or Windows/Linux client, use [Twinpoint 0.3 on both ends](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0). Its invitations are separate from 0.4.
