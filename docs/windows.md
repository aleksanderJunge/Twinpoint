# Twinpoint 0.4.3 for Mac

We recommend 0.4.3 on both Macs. The host shares selected windows. Each guest sees individual Mac windows, can arrange them beside their own apps and sees the other participants’ coloured pointers. The original apps keep running on the host. There is no call, microphone or audio stream.

## First run

Unzip **Twinpoint-Mac.zip** and open **Twinpoint.app** on a Mac running macOS 15.2 or later. The app works from its folder. The panel stays open through pairing and sharing. Closing or minimising it leaves the session running. Reopen it with the Dock icon, the pointer menu → **Show Twinpoint**, or **Window → Show Twinpoint** (⌘0) while Twinpoint is active. Copies you closed stay closed. The number beside the menu bar icon counts the shared windows.

This is a prototype with ad-hoc signatures and no Apple notarization. macOS may block a downloaded copy. You can check the [SHA-256 hashes](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.4.3/SHA256SUMS.txt) and [build from source](https://github.com/aleksanderJunge/Twinpoint/blob/v0.4.3/DEVELOPMENT.md). Leave your system security settings in place.

On the setup screen, choose the permissions you want to use, then **Continue**. Before a session, you can reopen **Permissions** from the pointer menu.

- **Host control** is for hosting interactive windows from other apps. Request it and review the system prompt. The relevant Privacy & Security pane is called **Device Control and Data Access** on macOS 27.2 and **Accessibility** on earlier systems such as macOS 15. Return and select **Verify Access**. Request pointer access if prompted. Guests and people trying the built-in examples can skip these steps. macOS permission alone never admits a guest.
- **Permissions verified** means both checks passed and a test pointer movement reached Twinpoint’s own window. The test never clicks in shared apps. If a permission is already enabled but still unavailable, fully quit Twinpoint with ⌘Q between sessions, reopen the same copy and verify again. You can also select **Check Host Permissions** while hosting. You still need to approve each person individually.
- **Local Network** is for direct connections on the same network. Request it while connected to Wi-Fi or Ethernet. [macOS decides when to show this prompt](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). If it doesn’t appear, try the connection and review **System Settings → Privacy & Security → Local Network**.
- **Window sharing** happens later. [The system picker](https://developer.apple.com/videos/play/wwdc2023/10053/?time=629) asks you to choose each window. There is no need to enable full-screen recording.

## Updates

After setup, Twinpoint checks the [latest stable GitHub release](https://github.com/aleksanderJunge/Twinpoint/releases/latest) when due, about once every 24 hours while running. It makes an unauthenticated request to api.github.com for public release metadata. GitHub receives normal request information such as your IP address. Twinpoint sends no invitation, names, input or window data. Disable **Automatically Check for Updates** in the pointer menu to opt out. **Check for Updates** works on demand.

An up arrow beside the menu icon and a link on the start panel indicate an available update. Open the release, download the Mac ZIP and quit Twinpoint between sessions before replacing your copy. You choose when to install. Version 0.4.0 requires this first download manually. Earlier 0.4 builds can connect. Update both ends to 0.4.3 for the original app icons and background control improvements. Review permissions for the new copy and create a fresh invite.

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

**If a connection fails**, use Local on the same Wi-Fi, check both clocks, verify that both Macs use 0.4 and replace the invitation. Avoid isolated guest Wi-Fi. On different networks, a router or carrier may block direct UDP or assign incompatible ports. Try a different connection on one side, such as a hotspot. Keep firewalls enabled. Network changes during a session may require reconnecting.

## Interacting with a window

**Host.** Work in the original window normally. Your pointer appears on the guests’ copies when it is over a visible part of a shared window. Guest pointers are click-through overlays. Granting interaction does not hand over your system mouse. A standard macOS app can still have a single selection or keyboard focus. Use different controls or different documents for simultaneous editing.

**Guest.** Move, resize, minimise and zoom copies locally. A resize scales the picture on your Mac. The source application and its executable files stay on the host.

### Dock icons

Each open window in a two-Mac session has its own viewer in the guest’s Dock. The host sends a small copy of the selected app’s icon. The guest adds the Twinpoint mark in the lower-right corner. A generic window icon appears when artwork is missing or the host uses an older build. Two documents from the same app can have matching icons. Right-click either icon to see its document title. Use the badge to distinguish remote copies from local apps. The host supplies the artwork, so an icon alone cannot verify identity.

Click a Dock icon to focus or restore a copy. **⌘W** closes that copy and removes its running viewer. Reopen it from **Open windows** in the pointer menu. **⌘0** returns to the session window. Quitting a viewer leaves the session open. Quitting the main Twinpoint app ends it. The one-Mac trial keeps all examples in one process. If a viewer cannot launch, Twinpoint can display a regular in-app window instead.

### Background windows

- **Guest** — A plain left click on an exposed, interactive copy can both activate it and act on the host. Moving over an exposed copy and scrolling can work without first switching apps. Keyboard input goes only to the active copy. Covered points and modified activation clicks do not click through.
- **Host** — Supported buttons, fields, sliders, scrollbars and some web controls can accept actions through macOS Accessibility while another app is in front. The exact window and control must still be identifiable. A covered area can only work through such a control.
- **Pointer gestures** — A visible part of an inactive app’s main window can receive a window-addressed gesture when no other document of that app has focus. Every point of a drag must be exposed. Some apps ignore inactive clicks. In that case click the original once on the host, then retry. Twinpoint never uses a global click or activates another app to force delivery.

| Action | How it works |
| --- | --- |
| Point | Move your mouse over the guest window. View-only guests can also point. |
| Click | Press standard buttons, checkboxes, radio controls and some links. |
| Edit | Click an editable field. Try typing, selection, **⌘A**, arrows, Shift + arrows, Delete, Backspace or Return in a multiline field. |
| Copy and paste | **⌘C** requests the selected text of a supported editable field. **⌘V** sends plain text from the guest. The limit is 4 KiB. Both actions require interaction access. The host clipboard is untouched. |
| Drag | Slider changes are continuous. Supported canvas gestures apply when released. Keep the gesture inside one control with the drag path clear. |
| Scroll | Use a wheel or trackpad for vertical scrolling. Mac apps vary in the scroll controls they expose. |
| Right-click | Opens a local menu with editing and display options. **Toggle Original Title Bar** reveals the top strip when you need to see it. |
| Cancel | **Esc** clears the current interaction. Switching windows cancels unfinished gestures. |

**Permissions and limits.** Only the host needs macOS Accessibility access for external app interaction. Review **Check Host Permissions** for the name of the control pane on your version of macOS. If you decide to allow Twinpoint, return and choose the action again. You can also admit with View Only and enable interaction later under the guest’s name. The OS permission is broader than the sharing session and stays in effect until you remove it. See [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

Input is restricted to the confirmed window and supported controls. Keep originals visible and unminimised. Some standard controls can work in a background window. If a control refuses input, bring the original forward, close sheets and move overlapping documents apart. Two same-app windows with identical bounds can be ambiguous. Moving one a little can help. Window controls, toolbars, menus, dialogs, known secure fields and some sensitive apps are excluded. Custom editors, cross-process browser views, games and protected content may only support viewing. Precise pointer routing uses a non-public CoreGraphics coordinate function that may change with macOS. If unavailable, Twinpoint declines these gestures. App-wide shortcuts, files, secondary windows and system dialogs are outside the shared view.

### When you see pointers but clicks do nothing

1. Check the guest window title. **View only** allows pointing. On the host, open the pointer menu, choose the guest’s name and review **Allow Interaction**. Restricted apps stay view only.
2. Have the host click the original document, close any open dialog and expose the area you’re trying to use. Overlaps elsewhere in the window can stay in place. The guest’s message distinguishes focus, blocked points, ambiguous windows and permissions.
3. In the host’s pointer menu, open the guest’s name to see the number of points, events that passed Twinpoint’s checks and the most recent refusal message. These are per-session counters. A click can generate several events. Acceptance means the request passed Twinpoint’s checks. The app may still ignore it.
4. To distinguish an app limitation from an input problem, share the separate **Examples/Window Lab.app** through the picker and try its checkbox. If that works and a particular editor does not, the editor may expose limited macOS controls.

## Stop or change access

Use the Twinpoint pointer icon on the host Mac.

- **Guest name → Revoke Interaction** changes that person to view only. **Revoke All Interaction** does this for everyone.
- **Guest name → Remove from Session** disconnects a guest.
- Under **Stop sharing**, select a document to stop just that stream. **Stop Sharing All Windows** leaves participants connected. Their existing permissions apply when you share again.
- **End Session** stops all streams, closes the guests’ copies and revokes the session permissions. Host documents stay open. Guests can choose **Leave Session** independently. Sleep and user switching also end the session.

Only share non-sensitive content with people you trust. Every admitted guest sees all selected windows. Switching tabs or files in a shared window can expose new content. Changes made during a session persist in the host app. A person with interaction access may activate a control that sends information, changes data or starts a purchase. Recipients can keep what appears on their own screens. Twinpoint does not record a session or synchronise clipboards.

## Verification

The tests launched two independent guest viewers, checked their macOS application identities, routed separate images and input, minimised and restored a copy, closed and reopened it, revoked access and verified teardown. An independent test process decoded the selected window number, screen location and window-relative location for clicks, drags and scrolling. This uses a test pipe. It does not exercise another app through the operating system’s event delivery service. Apple silicon testing also covered live captures of the test app’s own windows, independent guest windows, interactive edits on disposable AppKit controls, permission revocation, closing and reopening, a six-person room, a slow guest and simulated router filtering. The test pairs send encrypted data over local network sockets. The production helper discovered a public IPv4 mapping. A prior same-router public-address loopback attempt timed out.

Physical two-home connections, real public IPv6, external-app control through the macOS picker and Accessibility, and execution on Intel hardware remain unverified. The security design has not been independently audited.

For the board, offline Linux desktop or Windows/Linux client, use [Twinpoint 0.3 on both ends](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0). Its invitations are separate from 0.4.
