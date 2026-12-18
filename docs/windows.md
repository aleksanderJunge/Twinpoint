# Twinpoint 0.4 for Mac

Install the same build on the host and guest. The host shares selected windows. Each guest sees individual Mac windows, can arrange them beside their own apps and sees the other participants’ coloured pointers. The original apps keep running on the host. There is no call, microphone or audio stream.

## First run

Unzip **Twinpoint-Mac.zip** and open **Twinpoint.app** on a Mac running macOS 15.2 or later. The app works from its folder. The pointer icon in the menu bar stays available after you close the setup panel. During a session the number beside it counts the shared windows. On a guest Mac the app also appears in the Dock.

This is a prototype with ad-hoc signatures and no Apple notarization. macOS may block a downloaded copy. You can check the [SHA-256 hashes](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.4.0/SHA256SUMS.txt) and [build from source](https://github.com/aleksanderJunge/Twinpoint/blob/v0.4.0/DEVELOPMENT.md). Leave your system security settings in place.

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

**Guest.** Every shared document has a separate AppKit window. Move, resize, minimise or zoom copies locally. Use Mission Control, the Window menu or Command and the backtick key to switch between them. A resize scales the picture on your Mac. Close a copy without closing the original, then reopen it from the pointer menu. The source application and its executable files stay on the host.

| Action | How it works |
| --- | --- |
| Point | Move your mouse over the guest window. View-only guests can also point. |
| Click | Press standard buttons, checkboxes, radio controls and some links. |
| Edit | Click an editable field. Try typing, selection, **⌘A**, arrows, Shift + arrows, Delete, Backspace or Return in a multiline field. |
| Copy and paste | **⌘C** requests the selected text of a supported editable field. **⌘V** sends plain text from the guest. The limit is 4 KiB. Both actions require interaction access. The host clipboard is untouched. |
| Drag | Slider changes are continuous. Supported canvas gestures apply when released. Keep the gesture inside one control with the original window in front and unobstructed. |
| Scroll | Use a wheel or trackpad for vertical scrolling. Mac apps vary in the scroll controls they expose. |
| Right-click | Opens a local menu with editing and display options. **Toggle Original Title Bar** reveals the top strip when you need to see it. |
| Cancel | **Esc** clears the current interaction. Switching windows cancels unfinished gestures. |

**Permissions and limits.** Only the host needs macOS Accessibility access for external app interaction. After choosing **Allow Interaction**, if prompted, review **System Settings → Privacy & Security → Accessibility**. If you decide to allow Twinpoint, return and choose the action again. You can also admit with View Only and enable interaction later under the guest’s name. The OS permission is broader than the sharing session and stays in effect until you remove it. See [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

Input is restricted to the confirmed window and supported controls. Keep originals visible and unminimised. Some standard controls can work in a background window. If a control refuses input, bring the original forward, close sheets and move overlapping documents apart. Two same-app windows with identical bounds can be ambiguous. Moving one a little can help. Window controls, toolbars, menus, dialogs, known secure fields and some sensitive apps are excluded. Custom editors, cross-process browser views, games and protected content may only support viewing. App-wide shortcuts, files, secondary windows and system dialogs are outside the shared view.

## Stop or change access

Use the Twinpoint pointer icon on the host Mac.

- **Guest name → Revoke Interaction** changes that person to view only. **Revoke All Interaction** does this for everyone.
- **Guest name → Remove from Session** disconnects a guest.
- Under **Stop sharing**, select a document to stop just that stream. **Stop Sharing All Windows** leaves participants connected. Their existing permissions apply when you share again.
- **End Session** stops all streams, closes the guests’ copies and revokes the session permissions. Host documents stay open. Guests can choose **Leave Session** independently. Sleep and user switching also end the session.

Only share non-sensitive content with people you trust. Every admitted guest sees all selected windows. Switching tabs or files in a shared window can expose new content. Changes made during a session persist in the host app. A person with interaction access may activate a control that sends information, changes data or starts a purchase. Recipients can keep what appears on their own screens. Twinpoint does not record a session or synchronise clipboards.

## Verification

Apple silicon testing covered live captures of the test app’s own windows, independent guest windows, interactive edits on disposable AppKit controls, permission revocation, closing and reopening, a six-person room, a slow guest and simulated router filtering. The test pairs send encrypted data over local network sockets. The production helper discovered a public IPv4 mapping. A prior same-router public-address loopback attempt timed out.

Physical two-home connections, real public IPv6, external-app control through the macOS picker and Accessibility, and execution on Intel hardware remain unverified. The security design has not been independently audited.

For the board, offline Linux desktop or Windows/Linux client, use [Twinpoint 0.3 on both ends](https://github.com/aleksanderJunge/Twinpoint/releases/tag/v0.3.0). Its invitations are separate from 0.4.
