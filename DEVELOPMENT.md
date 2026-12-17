# Building Twinpoint

The Mac app uses Swift, AppKit, WebKit, Network, Security, CryptoKit, Virtualization, ScreenCaptureKit and the Accessibility APIs. The offline guest image uses Alpine Linux packages. See [the VM guide](Virtual/README.md) and [component manifest](Virtual/COMPONENTS.md). The separate portable client uses only the Go standard library and the same bundled HTML, CSS and JavaScript as the native app.

## Mac app

Use a Mac with recent Xcode Command Line Tools and a macOS 15.2 or newer SDK. Development used Swift 6.2.3 with the macOS 26.2 SDK in Swift 5 language mode. From the extracted source directory run the following for an Apple silicon host.

```sh
./prepare-guest.sh
./build.sh
```

A prepared image can also be reused from an existing 0.2 app. Point **GUEST_DIR** at the absolute path to its **Contents/Resources/Virtual** folder and omit the preparation step. The standard build creates **build/Twinpoint.app** for the current architecture and ad-hoc signs it with the virtualization entitlement. Only Apple silicon hosts can start the bundled ARM guest. A fresh module cache can take a few minutes.

Run **BUILD_DIR="$PWD/build/lite" ./build.sh --lite** to make a universal Intel and Apple silicon client that can join virtual desks without a bundled image or virtualization entitlement. This client can still host boards and share Mac windows. Use a distinct build directory for each variation.

## Portable guest

Go 1.21 or later is needed for the portable build. The supplied packages were built using Go 1.25.3. Run these commands from the same source directory. The first builds a guest for the current OS. The other two cross-compile 64-bit guests.

```sh
CGO_ENABLED=0 go build -trimpath -o Guest Guest.go
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o Twinpoint-Guest.exe Guest.go
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o Twinpoint-Guest Guest.go
```

The helper embeds the UI and serves it on a random loopback port. It opens a local URL in the default browser. Use **-no-open** to print the URL without launching the browser. Browser requests use an unguessable page token, same-origin checks and a per-connection session ID. The connector pins the exact certificate before transmitting the room secret. It batches completed HTTP responses on loopback to avoid buffering in browsers with idle streaming connections.

## Tests

Run from the source directory on macOS. The first two commands do not need the Linux image. For full verification use an Apple silicon Mac with the image prepared or GUEST_DIR configured.

```sh
./test.sh --board-only
./test.sh
./verify.sh
```

- **test.sh --board-only** tests board state and invite parsing without sockets.
- **test.sh** adds loopback TLS integration and six-person load checks. The number of checks includes assertions on delivered frames. The slow peer deliberately withholds acknowledgements.
- **verify.sh** runs the full suite, creates an isolated UI test build under **build/checks**, and writes images of its own test views under **screens** there. It also briefly creates a colored window belonging to the test process. That test uses only its own window and sends frames to a local test guest. It does not ask to control another application. With Go installed, the script also runs the guest program against the Swift host in a WebKit view.
- Use a graphical macOS session for the UI and window tests. The loopback tests need permission to create local sockets. Use **build.sh** for the actual app. The **--ui-test** build runs an automated script and exits.

## Design

**Sources/Transport.swift** builds an ephemeral P-256 identity in memory for the Apple TLS stack. The invite contains a literal private IPv4 endpoint, a SHA-256 fingerprint of the DER leaf, and a 192-bit random token. The connection uses TLS 1.3. The host verifies the token, then asks the person hosting for approval. Keep invitations private and use an authenticated channel to compare the displayed challenge. The visual code identifies a pending request, not the person behind it.

**Sources/Room.swift** runs one authoritative host on the main queue. Peer messages are four-byte big-endian lengths followed by JSON. The host assigns participant IDs, limits guests and input size, and tracks readiness and heartbeats. There is one outstanding frame per guest under normal operation. A newer pending frame replaces the previous one. Frame acknowledgements are per connection. A timeout permits recovery from a missed acknowledgement. When a guest leaves, their drag and press permissions expire. Only local native host UI messages reach host administration.

**Sources/Board.swift** stores notes, drag ownership, revision numbers, ink and a monotonically increasing surface ID. Board and window annotations are separate. Coordinates are normalized to the displayed content, independent of client size. The host rejects events for a stale surface. The guest code can display simultaneous cursors even when input to a third-party app has to follow its own UI semantics.

**Sources/Capture.swift** handles single-window selection, checks the returned app and window, configures video only, and converts changed frames to JPEG. Only the CAPTURE_TEST compilation flag exposes a test function for the fixture’s own window and local host. **Sources/Overlay.swift** draws guest cursors and marks in a transparent click-through panel when the selected window is in front and unobstructed. The host can operate the original app normally. Standard controls may support an optional Accessibility press. No guest-supplied key events, shell commands, filesystem paths or global mouse events are executed.

**Sources/Desktop.swift** and **Sources/main.swift** manage the app, windows, local-only bridge, status control and consent dialogs. **Resources/UI** supplies the application interface. Production WebKit navigation is restricted to the bundled page. **Guest.go** and **Resources/portable.js** implement the alternate guest connection. Neither client needs a cloud service.

## Remaining manual checks

Use two authorized devices on a trusted network. Compare the joining code, try simultaneous drawing, and confirm that replacing the invite stops a new join with the old copy. Choose a disposable app window through the system picker. Check scaling, switching tabs, window visibility, resizing, and stopping via the menu bar. If you decide to test the optional control path, use a harmless standard control, revoke it immediately, and confirm the hand tool disappears. Do not test on a sensitive document or a button that submits an action.
