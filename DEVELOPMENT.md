# Building Twinpoint

## Twinpoint 0.5.2 · native windows

Download the [0.5.2 source archive](https://github.com/aleksanderJunge/Twinpoint/releases/download/v0.5.2/Twinpoint-Source.zip) or clone this repository and check out `v0.5.2`. Building and testing locally require no release key.

Use a Mac with recent Xcode Command Line Tools, a macOS 15.2 or newer SDK and Go 1.26 or later. The toolchain directive pins Go 1.27.5. The first build may need to download it. The Mac app uses AppKit, SwiftUI, ScreenCaptureKit, Accessibility, ImageIO, Network, Security and CryptoKit. The Go helper provides the direct peer transport. Window sharing uses native views. A separate, optional diagnostic sample loads a generated PDF and a local HTML page using PDFKit and WebKit. The [Sparkle preparation script](Tools/prepare-sparkle.sh) downloads the official 2.11.0 archive, checks its pinned SHA-256 digest, extracts the SDK and verifies its signatures. Reuse the cached archive under **build/vendor** for offline builds. The app includes the framework license and its embedded helpers.

```sh
go mod download
go mod verify
./build.sh
./verify.sh --offscreen
```

The production app is **build/native/release/Twinpoint.app**. The separate **Window Lab.app** in the same directory is a disposable host app with a New Window command. Release binaries are universal. Signing defaults to ad hoc. To give macOS a stable identity across updates, set **TWINPOINT_DEVELOPER_ID** to the full name of an installed Developer ID Application certificate. A configured identity must work for every component. The build fails on a signing error. Notarization is separate from code signing and from Sparkle’s update signatures. **./build.sh --debug** builds only the local architecture with a separate bundle ID. Use **BUILD_DIR** to set a different build root. For release packaging use a clean checkout and an empty destination.

```sh
python3 -B Tools/package-native.py build/downloads
```

The package script checks universal executables, app signatures, the signed sample app, six signed viewer bundles and a clean source archive. For a custom build root pass **--build /path/to/release**. Only a maintainer with the matching update key can sign a public release. Building and testing an app needs no signing secret.

### Publishing a release

1. Increase **CFBundleShortVersionString** and **CFBundleVersion** together. Keep the signed feed and versioned ZIP locations in [Info.plist](Native/Info.plist), [Updates.swift](Native/Updates.swift) and [sparkle_feed.py](Tools/sparkle_feed.py) consistent.
2. Complete the tests below, commit the source, build from that revision and run the package script. It uses the **local.twinpoint.windows.updates** account in the maintainer’s login Keychain. Only the Ed25519 public key belongs in source control. Keep a secure backup of the private key outside this repository. Never distribute it or put it in a ZIP. See [Sparkle signing and key rotation](https://sparkle-project.org/documentation/#signing-your-updates).
3. Inspect **SHA256SUMS.txt** and verify the two app archives after extraction. Tag that same commit and publish **Twinpoint-Mac.zip**, **Twinpoint-Source.zip**, **Twinpoint-Update.zip**, **appcast.xml** and **SHA256SUMS.txt** on the corresponding stable GitHub release. Each archive and feed must stay byte-for-byte unchanged. The first ZIP includes Window Lab and the guide. The updater downloads only the signed app archive.
4. Fetch the public latest release and compare all asset hashes, including **releases/latest/download/appcast.xml**. A draft or prerelease must never replace the stable feed.

Forks should use their own feed, signing identity, bundle identifier and tag URLs before enabling distribution. An Ed25519 update signature is separate from Apple Developer ID signing and notarization.

### How the Mac app works

- [Permissions](Native/Permissions.swift) and [Verification](Native/Verification.swift) use the system prompt and recheck access after activation. There is no mandatory setup step. Once access is ready, a tagged movement targets Twinpoint’s own key window. A missing receipt cannot produce a verified status. Launching or updating never triggers a window-control prompt. Only a local Permissions action or Allow Interaction can request it. A delayed grant carries one unchanged session, viewer and window set for up to 90 seconds. The separate pointer request requires an explicit recovery action. Joining and view-only sharing work without control access. The developer-only checker has a different bundle ID and is absent from the Mac package. Local Network is requested through actual use as described in [TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). Window capture uses the system picker.
- [ControlTest](Native/ControlTest.swift) starts the [offline sample](Examples/ControlSample.swift) only on a local request. The app validates the bundled path, identifier, PID and window number. Test actions use the usual MacWindow adapter. Only the sample window number and fixed result flags return over the pipe. No sample content is shared. The test never receives an app, action or field from a network peer.
- [Interaction Report](Native/Diagnostics.swift) combines per-session counters, fixed readback types, access state and local refusal reasons. A viewer requests readbacks with **results** on the ordinary frame acknowledgement. **feedback** uses the current surface, version, grant and a fixed effect enum. Unrecognized types are ignored. A pointer sent via CoreGraphics is counted separately from verified results.
- [Updates](Native/Updates.swift) uses [Sparkle’s signed feeds](https://sparkle-project.org/documentation/#signing-feeds-optional) and verifies the archive before extraction. The updater accepts only a higher version and build number from this repository. The menu opt-out migrates from 0.4. Its installation delegate leaves the verified update pending until normal termination. Viewer processes never start an updater.
- [Application](Native/Application.swift), [Setup](Native/Setup.swift) and [Menu](Native/Menu.swift) implement the short pairing panel, local consent, participant management, stop actions and session teardown. The app keeps a normal Dock presence. The session panel can be closed or reopened independently from the guest windows.
- [Sharing](Native/Sharing.swift) owns the single system picker and a separate capture per window. Each selection gets its own geometry, gesture state and click-through overlay. Frame capture is capped at 24 fps and 1920 × 1280 per window. No sound, microphone or child windows are included. The built-in trial can explicitly capture its own two sample documents using current-process content.
- [Session](Native/Session.swift) stores the host's transient window IDs, per-guest permissions and flow control. Every image has a binary header with the byte 0x84 and three big-endian UInt32 fields for the window, geometry version and frame number. Start with one unacknowledged picture per window. After an in-order **seen** with **pipeline**, allow two when the acknowledged picture took at most 240 ms, the current picture is no older than 240 ms and the pair is at most 512,000 bytes. Each window keeps only its newest unsent image. Each peer has a 3,000,000-byte limit across windows. Input references the most recently acknowledged frame and current access version. Guests cannot address a PID, trigger the picker, grant access or close source windows.
- [Bands](Native/Bands.swift) implements the optional **bands** acknowledgment. When at least one viewer supports it, the capture queue compares actual BGRA rows against one private snapshot, up to 9.4 MiB per active stream. For a local change no taller than one third of the picture after alignment and margins, a second JPEG can encode just those rows. The payload after the ordinary header is ASCII **TPB1**, top row and full height as unsigned 16-bit big-endian values, then the JPEG. The receiver checks its predecessor, version, dimensions, height and bounds before composition. Older viewers, skipped captures, skipped sends, new copies and changed geometry start with a full JPEG. The owner keeps encoding a complete image for recovery and other viewers. This trades some local encoding and memory for fewer transmitted bytes.
- [DockCopy](Native/DockCopy.swift) allocates a fixed, pre-signed [viewer](Native/DockWindowApp.swift) per open copy so each guest document has a regular app identity in the Dock. The private [channel](Native/DockChannel.swift) uses bounded, length-prefixed messages on inherited pipes. The parent retains the invitations, connection and grant state. Closing the pipes exits the viewer. Receiver acknowledgements follow actual image decode. No remote field selects a program or path. The viewer’s Dock menu exposes the document title.
- [DockArtwork](Native/DockArtwork.swift) accepts only canonical base64 containing 128 × 128 straight RGBA pixels. The guest renders a trusted local badge over the artwork. The optional metadata fits older 0.4 readers. The [Dock tile API](https://developer.apple.com/documentation/appkit/nsdocktile) provides per-app and minimised-window icons. Distinct viewer app bundles are built and signed inside the outer app using [Apple’s nested code layout](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).
- [RemoteWindows](Native/RemoteWindows.swift) and [RemoteView](Native/RemoteView.swift) provide independent NSWindows and translate input from the scaled visible image. A host-side window close retires only its ID. A local close pauses delivery until reopening. The sender of a copy request must still have the active window, matching access, a fresh nonce and an unchanged local clipboard before text is accepted.
- [MacWindow](Sources/MacWindow.swift) resolves the process, geometry, unique AX window and control ancestry. Background actions use scoped AX operations. For web controls we can use an explicitly advertised [AXPress action](https://developer.apple.com/documentation/applicationservices/1462053-axuielementcopyactionnames). Process-directed pointer gestures require the focused foreground window or the inactive app’s exact main window with no conflicting focus. The chosen window has to receive every sampled point in [AppKit hit testing](https://developer.apple.com/documentation/appkit/nswindow/windownumber%28at%3Abelowwindowwithwindownumber%3A%29). An AppKit event carries the window number. The optional non-public CoreGraphics coordinate setter CGEventSetWindowLocation supplies the separate window point after setting the screen point. See [WebKit’s declaration](https://github.com/WebKit/WebKit/blob/main/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h). Without the setter the app declines these events. No raw keyboard events are sent. [WindowInteraction](Sources/WindowInteraction.swift) retains per-participant and per-window editing state.
- [Room](Sources/Room.swift) and [Transport](Sources/Transport.swift) retain the pinned TLS session and host admission. Version 4 dispatch is separate from the classic room. Public invitation prefixes distinguish the apps. The underlying [direct transport](docs/internet.md) stays the same.

### Sharing back and input

The v4 hello and admission messages negotiate **shareBack**. A native client without the flag stays one-way. Each guest publisher is a private pair with the inviter, using the existing TLS connection. Only the inviter receives that guest’s announcements and frames. The receiver resolves the sender from the admitted connection. Each direction has its own integer IDs, image acknowledgments, grants, focus and input queue. No guest can pick a local window by name or OS identifier. Image-sized messages are enabled only after admission, with a separate limit on surface metadata.

[MacWindow](Sources/MacWindow.swift) validates the exact window and field, even on inactive documents. The fallback for an obscuring sibling walks a bounded path and refuses ambiguous controls. The upper strip accepts only verified text fields away from window controls. After both window selection and a control grant, [Electron’s accessibility opt-in](https://www.electronjs.org/docs/latest/tutorial/accessibility#macos) can prepare its tree before input arrives. Text hits are UTF-16 offsets, adjusted at composed-character boundaries and checked against actual range bounds. Web fields may require element focus. The app never raises a document or sends global keystrokes to obtain it. A short-lived caret stores a range and value digest. When focus or a write is asynchronous, the hub checks the result on later turns of the main loop. Only an Electron tree opt-in that returned a transient error may be checked and requested once more after a short delay. A timeout, changed access, blur, resize, disconnection or a switch to another window cancels the input queue. No guest mutation is retried after an uncertain result.

The queue keeps up to 64 pending commands per guest, including selection, copy and subsequent clicks in the same window. Only adjacent drag samples may replace each other. A receipt expires at 750 ms and buffered commands age out at 800 ms. A release can carry a one-use **click** token. The owner echoes it to the originating viewer after accepting the release. The viewer draws a short ring at its own stored point and discards late, revoked and duplicate receipts. Verified results still use the distinct **effect** field.

[Text geometry and editing](Sources/WindowInput.swift) use UTF-16 coordinates and whole graphemes. The private caret keeps its fixed selection endpoint and a digest of the actual field value. In a web editor it tracks only the offsets of spaces supplied by the guest, since a renderer can represent them as U+00A0 and change that representation when the following character is added or removed. Owner-authored nonbreaking spaces remain significant. PDFKit can report a selected string without a field range. The adapter verifies the document and the changed selection, then retains only a digest for an explicit, same-viewer copy. A document selection never authorizes typing.

### Testing 0.5.2

**./verify.sh --offscreen** runs Go and Swift tests and the native network lab twice. The second pass uses **TWINPOINT_TEST_LINK=home**. Only the test Go helper recognizes that option. It delays outgoing datagrams by 35 ms each way, adds 12 ms of jitter every 41st datagram and drops one in 113. Frames, control grants and commands all travel over the real local UDP/QUIC and TLS transports. Pipes provide only bootstrap, test steps and observations. This separate build renders an NSView into memory, starts a guest and an accessory viewer in their own processes, and never orders a visible test window. It also checks the temporary sample process in an offscreen configuration. It does not test desktop focus, cross-process permission, a specific third-party app, NAT traversal or an actual WAN.

For the desktop suite, use **./verify.sh** or **./build.sh --test** in an unlocked, dedicated graphical Mac session. These runs bring temporary windows forward and save test screenshots under **build/native/test/screens**. The shipping app lacks all test-only picker, input and network hooks. For extra network checks run **go test -race ./internal/direct** and **go vet ./...**.

The [typing integration test](Tests/Native/OwnedTyping.swift) drives a separate signed Dock viewer and [guest process](Tests/Native/InputPeer.swift) across loopback QUIC and TLS. It uses a captured, test-owned NSWindow, real Accessibility elements and a separate observer for native values, DOM values and input events. It covers Unicode, selection, a burst of keystrokes, a form in the header, an obscured document and revoked input. Its offline HTML fixture uses the deprecated in-process WebKit view solely to let the test host access its own fields without system-wide Accessibility permission. Expect a deprecation warning in the test target. Run **./native.sh --test --only-typing** for this part alone. Prefix it with **TWINPOINT_TEST_LINK=home** to exercise the same keyboard path with a slow link. A locked desktop blocks this test. The [offscreen control fixture](Tests/Native/HiddenControls.swift) exposes only its own unordered NSWindow. It sends mouse events and AppKit text commits through a separate viewer, models the key-window condition and checks the real control or DOM afterward. The [PDF test](Tests/Native/PDFChecks.swift) feeds decoded window points to PDFKit and verifies the result over Accessibility. Neither test posts desktop input. The [picture tests](Tests/Native/BandChecks.swift) check row orientation, decoding order, lost predecessors, lifecycle resets and the size of four rendered text updates. The visible desktop suite remains the check for real focus, event routing and capture.

For routine testing, use **Permissions → Test in a Sample Window** once Twinpoint has control access. It opens a disposable window and tests a web editor with a word, a space and another word in separate steps.

**Developer-only cross-process test.** The optional **./native.sh --typing** build and **Tools/check-typing.sh --request** exercise the dedicated, separate checker. The checker needs its own Accessibility permission. In System Settings enable only **Twinpoint Typing Check**, rerun **Tools/check-typing.sh** and remove that entry afterwards. Rebuild before testing changed sources. macOS may require removing and re-adding a rebuilt ad-hoc app. This fixture uses modern WKWebView, an independently launched target app, a real TLS session and a synthetic frame so it never needs permission to capture another app. A missing permission fails the check.

Run **python3 -B Tools/verify-updates.py** to test automatic installation. It builds disposable apps with isolated IDs and a throwaway signing key, serves only on loopback, and checks that an authentic update waits until quit and a tampered feed or ZIP leaves the installed app unchanged.

The [addressing test](Tests/Native/Addressing.swift) sends serialised events through a pipe to a separate process that owns a disposable AppKit window. It checks decoded local and global coordinates and event types without posting to another app. The integration tests cover five guests and a host, six independent windows, permission changes, stale input, pressure from a slow connection, two real captures of a test application's windows, application-owned sample controls, resizing, closing, restoration, and disconnection. The tests leave Accessibility settings unchanged. For a manual check, use the [0.5 guide](docs/windows.md) with the separate Window Lab application, then pair two physical Macs on different networks.

## Classic build · 0.3

The remaining instructions refer to the 0.3 board, Linux VM and portable clients. Use **--classic** to select their build or verification path. Invitations are incompatible across major interaction modes.

The Mac app uses Swift, AppKit, WebKit, Network, Security, CryptoKit, Virtualization, ScreenCaptureKit and the Accessibility APIs. The offline guest image uses Alpine Linux packages. See [the VM guide](Virtual/README.md) and [component manifest](Virtual/COMPONENTS.md). The portable client uses the same HTML, CSS and JavaScript as the native app. Both platforms share the Go transport in [internal/direct](internal/direct). Its dependencies are pinned in **go.mod** and **go.sum**.

## Mac app

Use a Mac with recent Xcode Command Line Tools, a macOS 15.2 or newer SDK and Go 1.26 or newer. The Go toolchain directive selects Go 1.27.5. Go may download this toolchain on the first build. Preparing a guest image also requires Python 3.9+ and curl. Development used Swift 6.2.3 with the macOS 26.2 SDK in Swift 5 language mode. From the extracted source directory run the following for an Apple silicon host.

```sh
go mod download
go mod verify
./prepare-guest.sh
./build.sh --classic
```

A prepared image can also be reused from an existing 0.3 or 0.2 app. Point **GUEST_DIR** at the absolute path to its **Contents/Resources/Virtual** folder and omit the preparation step. The standard build creates **build/Twinpoint.app** for the current architecture and ad-hoc signs it with the virtualization entitlement. Only Apple silicon hosts can start the bundled ARM guest. A fresh module cache can take a few minutes. The signed helper under **Contents/Helpers** owns the direct UDP connection. The build also creates **build/Window Lab.app**, a separate AppKit sample without networking. It can be shared like any other window.

Run **BUILD_DIR="$PWD/build/lite" ./build.sh --lite** to make a universal Intel and Apple silicon client that can join virtual desks without a bundled image or virtualization entitlement. This client can still host boards and share Mac windows. Use a distinct build directory for each variation.

## Portable guest

The 0.3 packages were built using Go 1.27.5. Run these commands from the same source directory. The first builds a guest for the current OS. The other two cross-compile 64-bit guests.

```sh
CGO_ENABLED=0 go build -buildvcs=false -trimpath -o Guest Guest.go
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o Twinpoint-Guest.exe Guest.go
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o Twinpoint-Guest Guest.go
```

The Windows and Linux guest helper embeds the UI and serves it on a random loopback port. It opens a local URL in the default browser. Use **-no-open** to print the URL without launching the browser. Browser requests use an unguessable page token, same-origin checks and a per-connection session ID. The connector pins the exact certificate before transmitting the room secret. It batches completed HTTP responses on loopback to avoid buffering in browsers with idle streaming connections.

## Tests

Run from the source directory on macOS. The first three commands do not need the Linux image. For full verification use an Apple silicon Mac with the image prepared or GUEST_DIR configured.

```sh
go test ./...
./test.sh --board-only
./test.sh
./verify.sh --classic
```

- **go test ./...** checks ticket validation, address filtering, STUN transaction matching, direct IPv4 and IPv6, encrypted transfer, a pair of simulated home routers and cancellation. Run **go test -race ./internal/direct** to check concurrent use.
- **test.sh --board-only** tests board state and invite parsing without sockets.
- **test.sh** adds loopback TLS integration and six-person load checks. The number of checks includes assertions on delivered frames. The slow peer deliberately withholds acknowledgements.
- **verify.sh --classic** runs the full suite, creates an isolated UI test build under **build/checks**, and writes images of its own test views under **screens** there. It also briefly creates a colored window belonging to the test process. That test uses only its own window and sends frames to a local test guest. It does not ask to control another application. The script also runs a portable guest against the Swift host in WebKit. The UI tests use a loopback-only Go fixture with simulated inbound filtering. They capture an AppKit window from the test process and exercise its controls through an in-process adapter. These tests do not grant Accessibility permission or certify third-party app behavior.
- Use a graphical macOS session for the UI and window tests. The loopback tests need permission to create local sockets. Use **build.sh --classic** for the classic app. The **--ui-test** build runs an automated script and exits.

## Checking a home network

The normal tests are local. Run the production helper with **-check-network** to issue an IPv4 STUN lookup and check for a native global IPv6 route. It reports booleans only. For an optional self-connection test, run the commands below. This contacts Cloudflare STUN and the computer’s own public endpoints. A router without NAT loopback can fail this test even if two different homes could connect.

```sh
build/Twinpoint.app/Contents/Helpers/TwinpointLink -check-network
TWINPOINT_NAT_TEST=1 go test -count=1 -run TestLiveNATLoopback ./internal/direct
```

See the [Internet pairing guide](docs/internet.md) for the network boundary, direct route negotiation and troubleshooting.

## Design

**Sources/Transport.swift** builds an ephemeral P-256 identity in memory for the Apple TLS stack. The local invite contains a literal private IPv4 endpoint, a SHA-256 fingerprint of the DER leaf, and a 192-bit random token. The connection uses TLS 1.3. The host verifies the token, then asks the person hosting for approval. Keep invitations private and use an authenticated channel to compare the displayed challenge. The visual code identifies a pending request, not the person behind it.

**Sources/Room.swift** runs one authoritative host on the main queue. Peer messages are four-byte big-endian lengths followed by JSON. The host assigns participant IDs, limits guests and input size, and tracks readiness and heartbeats. There is one outstanding frame per guest under normal operation. A newer pending frame replaces the previous one. Frame acknowledgements are per connection. A timeout permits recovery from a missed acknowledgement. When a guest leaves, their drag and press permissions expire. Only local native host UI messages reach host administration.

**Sources/Board.swift** stores notes, drag ownership, revision numbers, ink and a monotonically increasing surface ID. Board and window annotations are separate. Coordinates are normalized to the displayed content, independent of client size. The host rejects events for a stale surface. The guest code can display simultaneous cursors even when input to a third-party app has to follow its own UI semantics.

**Sources/Internet.swift** starts the bundled Go link helper with private pipes. Each pending invitation owns a separate process. Once authenticated, it belongs to the connected visitor. Canceling or replacing an unused offer leaves admitted peers alone. Both the native helper and portable guest use the same address, ticket and QUIC code. Internet rooms bind their underlying Swift TCP listener to loopback.

**Sources/Capture.swift** checks the picker result, captures a single window without audio and publishes changed frames. **Sources/Overlay.swift** draws guest pointers and ink over the original window. Only test builds can select the fixture window programmatically, and even then only for the test’s own process and a loopback host.

**Sources/WindowInput.swift** parses the limited input vocabulary. **Sources/Room.swift** checks the authenticated guest ID, active grant generation, 60-second expiry, share generation, frame and rate. Requests are separate from grants. Local preview input has its own host-only switch. **Sources/WindowInteraction.swift** stores per-person field handles, limits gesture paths and clears unfinished input on revocation. **Sources/MacWindow.swift** checks the selected process, window geometry, focus, stacking and the clicked Accessibility element. The macOS adapter edits supported fields through Accessibility text and selection attributes. It can also post bounded mouse gestures and scroll events to the selected app process while the shared window is frontmost and unobstructed. It never posts keyboard shortcuts, absolute system mouse events or a general desktop input stream.

**Sources/Desktop.swift** and **Sources/main.swift** manage the app, windows, local-only bridge, status control and consent dialogs. **Resources/UI** supplies the application interface. Production WebKit navigation is restricted to the bundled page. **Guest.go** and **Resources/portable.js** implement the alternate guest connection. The portable guest connects to the same peer protocol in process.

## Build release archives

Build the two Mac variants separately and run the cross-compiles above with output names under **build/release/guests**. When updating dependencies, refresh the notices with **python3 Tools/notices.py** and rebuild both Mac variants. Check and commit the intended release tree before archiving.

```sh
BUILD_DIR="$PWD/build/release/mac" ./build.sh --classic
BUILD_DIR="$PWD/build/release/lite" ./build.sh --lite
mkdir -p build/release/guests
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o build/release/guests/Twinpoint-Guest.exe Guest.go
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o build/release/guests/Twinpoint-Guest Guest.go
python3 Tools/package.py build/downloads
```

**Tools/package.py** checks signatures, versions and executable permissions, archives the committed source and writes SHA256SUMS.txt. Use **--vm-sources** with a matching Linux source ZIP to include the separate component sources. Keep it alongside the distributed Mac host. The pinned guest and dependency inputs are unchanged from 0.2.

## Remaining manual checks

Use authorized devices on two separate home networks. Exchange private pairing codes, compare the approval code, try simultaneous drawing, replace the invitation and verify that the previous one expires. Repeat using a Windows or Linux guest. On a Mac, open the separate **Window Lab.app** and choose it through the system picker. With host approval and macOS Accessibility permission, test a field, slider, checkbox, scroll area and canvas. Revoke during a drag. Confirm that changing windows and expiry prevent further edits. Use disposable content and avoid personal documents and accounts.
