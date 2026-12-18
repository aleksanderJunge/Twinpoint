# Building Twinpoint

## Twinpoint 0.4 · native windows

Use a Mac with recent Xcode Command Line Tools, a macOS 15.2 or newer SDK and Go 1.26 or later. The toolchain directive pins Go 1.27.5. The first build may need to download it. The Mac app uses AppKit, SwiftUI, ScreenCaptureKit, Accessibility, ImageIO, Network, Security and CryptoKit. The Go helper provides the direct peer transport. This target has no VM image or WebKit dependency.

```sh
go mod download
go mod verify
./build.sh
./verify.sh
```

The production app is **build/native/release/Twinpoint.app**. The separate **Window Lab.app** in the same directory is a disposable host app with a New Window command. Both bundles and the helper are universal and ad-hoc signed. **./build.sh --debug** builds only the local architecture with a separate bundle ID. Use **BUILD_DIR** to set a different build root. For release packaging use a clean checkout and an empty destination.

```sh
python3 Tools/package-native.py build/downloads
```

The package script verifies both signatures, all executables and their architectures, the six signed viewer bundles, and the source archive against the committed files. It writes the Mac and source ZIPs plus a SHA-256 manifest. For a custom build root pass **--build /path/to/release**.

### How the Mac app works

- [Permissions](Native/Permissions.swift) and [Verification](Native/Verification.swift) check Accessibility before querying pointer posting. Verify Access sends a tagged movement to Twinpoint’s own process and checks its receipt on the intended window. A failed or expired test cannot claim success. The optional Local Network request uses the no-payload UDP approach in [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). The picker handles window sharing consent.
- [Updates](Native/Updates.swift) queries the [GitHub latest release endpoint](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) with an ephemeral, unauthenticated HTTPS session. It verifies the version and expected Mac asset, caches the result and displays updates without replacing code. Automated tests use in-memory preferences and synthetic metadata.
- [Application](Native/Application.swift), [Setup](Native/Setup.swift) and [Menu](Native/Menu.swift) implement the short pairing panel, local consent, participant management, stop actions and session teardown. The app keeps a normal Dock presence. The session panel can be closed or reopened independently from the guest windows.
- [Sharing](Native/Sharing.swift) owns the single system picker and a separate capture per window. Each selection gets its own geometry, gesture state and click-through overlay. Frame capture is capped at 24 fps and 1920 × 1280 per window. No sound, microphone or child windows are included. The built-in trial can explicitly capture its own two sample documents using current-process content.
- [Session](Native/Session.swift) stores the host's transient window IDs, per-guest permissions and flow control. Every image has a binary header with the byte 0x84 and three big-endian UInt32 fields for the window, geometry version and frame number. Each peer can have one unacknowledged picture and one replacement per window, with a 3 MB in-flight budget across windows. Input references the most recently acknowledged frame and current access version. Guests cannot address a PID, trigger the picker, grant access or close source windows.
- [DockCopy](Native/DockCopy.swift) allocates a fixed, pre-signed [viewer](Native/DockWindowApp.swift) per open copy so each guest document has a regular app identity in the Dock. The private [channel](Native/DockChannel.swift) uses bounded, length-prefixed messages on inherited pipes. The parent retains the invitations, connection and grant state. Closing the pipes exits the viewer. Receiver acknowledgements follow actual image decode. No remote field selects a program or path. The viewer’s Dock menu exposes the document title.
- [DockArtwork](Native/DockArtwork.swift) accepts only canonical base64 containing 128 × 128 straight RGBA pixels. The guest renders a trusted local badge over the artwork. The optional metadata fits older 0.4 readers. The [Dock tile API](https://developer.apple.com/documentation/appkit/nsdocktile) provides per-app and minimised-window icons. Distinct viewer app bundles are built and signed inside the outer app using [Apple’s nested code layout](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).
- [RemoteWindows](Native/RemoteWindows.swift) and [RemoteView](Native/RemoteView.swift) provide independent NSWindows and translate input from the scaled visible image. A host-side window close retires only its ID. A local close pauses delivery until reopening. The sender of a copy request must still have the active window, matching access, a fresh nonce and an unchanged local clipboard before text is accepted.
- [MacWindow](Sources/MacWindow.swift) resolves the process, geometry, unique AX window and control ancestry. Background actions use scoped AX operations. For web controls we can use an explicitly advertised [AXPress action](https://developer.apple.com/documentation/applicationservices/1462053-axuielementcopyactionnames). Process-directed pointer gestures require the focused foreground window or the inactive app’s exact main window with no conflicting focus. The chosen window has to receive every sampled point in [AppKit hit testing](https://developer.apple.com/documentation/appkit/nswindow/windownumber%28at%3Abelowwindowwithwindownumber%3A%29). An AppKit event carries the window number. The optional non-public CoreGraphics coordinate setter CGEventSetWindowLocation supplies the separate window point after setting the screen point. See [WebKit’s declaration](https://github.com/WebKit/WebKit/blob/main/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h). Without the setter the app declines these events. No raw keyboard events are sent. [WindowInteraction](Sources/WindowInteraction.swift) retains per-participant and per-window editing state.
- [Room](Sources/Room.swift) and [Transport](Sources/Transport.swift) retain the pinned TLS session and host admission. Version 4 dispatch is separate from the classic room. Public invitation prefixes distinguish the apps. The underlying [direct transport](docs/internet.md) stays the same.

### Testing 0.4

**./verify.sh** runs Go tests, the established Swift checks, and the native integration suite. Use a graphical Mac session with loopback networking. **./build.sh --test** runs just the native suite. It creates temporary windows in its own process and stores screenshots under **build/native/test/screens**. The test-only helper uses loopback addresses and simulated filtering. The compiled distribution lacks the test-only picker and networking hooks. Run **go test -race ./internal/direct** and **go vet ./...** for extra network checks.

The [addressing test](Tests/Native/Addressing.swift) sends serialised events through a pipe to a separate process that owns a disposable AppKit window. It checks decoded local and global coordinates and event types without posting to another app. The integration tests cover five guests and a host, six independent windows, permission changes, stale input, pressure from a slow connection, two real captures of a test application's windows, application-owned sample controls, resizing, closing, restoration, and disconnection. The tests leave Accessibility settings unchanged. For a manual check, use the [0.4 guide](docs/windows.md) with the separate Window Lab application, then pair two physical Macs on different networks.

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
