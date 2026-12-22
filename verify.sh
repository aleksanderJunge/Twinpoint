#!/bin/bash
# Mac integration checks with local-only network fixtures.
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
    --classic) ;;
    ""|--offscreen)
        go test -count=1 ./...
        ./test.sh
        if [[ "${1:-}" == --offscreen ]]; then
            ./native.sh --test --offscreen
            TWINPOINT_TEST_LINK=home "${BUILD_DIR:-$PWD/build/native}/offscreen/Twinpoint.app/Contents/MacOS/Twinpoint" --offscreen
            exit
        fi
        exec ./native.sh --test ;;
    *) echo "Usage: ./verify.sh [--offscreen|--classic]" >&2; exit 2 ;;
esac
export BUILD_DIR="${BUILD_DIR:-$PWD/build/checks}"
mkdir -p "$BUILD_DIR/cache"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
core=(Sources/Transport.swift Sources/Board.swift Sources/Room.swift Sources/WindowInput.swift)
compile() {
    swiftc -target "$(uname -m)-apple-macos15.2" -module-cache-path "$BUILD_DIR/cache" "$@"
}
go test -count=1 ./...
./test.sh
./build.sh --ui-test
mkdir -p "$BUILD_DIR/screens"
(cd "$BUILD_DIR/screens" && ../Twinpoint.app/Contents/MacOS/Twinpoint)
compile -D CAPTURE_TEST "${core[@]}" Sources/Overlay.swift Sources/Capture.swift Sources/WindowInteraction.swift Sources/MacWindow.swift \
    Tests/WindowStream.swift -o "$BUILD_DIR/stream-test"
"$BUILD_DIR/stream-test"
if [[ "$(uname -m)" = "arm64" ]]; then
    compile -D VMTEST "${core[@]}" Sources/Machine.swift Sources/VirtualDesk.swift \
        Tests/Virtual.swift -o "$BUILD_DIR/virtual-test"
    codesign --force --sign - --entitlements Virtual/VM.entitlements "$BUILD_DIR/virtual-test"
    "$BUILD_DIR/virtual-test" "$BUILD_DIR/Twinpoint.app/Contents/Resources/Virtual" "$PWD/Examples/Swatches.py" "$BUILD_DIR/screens"
fi
CGO_ENABLED=0 go build -tags twinpointtest -buildvcs=false -trimpath -o "$BUILD_DIR/guest" Guest.go
compile -D PORTABLE_TEST "${core[@]}" Sources/Internet.swift Tests/Portable.swift -o "$BUILD_DIR/portable-test"
"$BUILD_DIR/portable-test" "$BUILD_DIR/guest" "$BUILD_DIR/Twinpoint.app/Contents/Helpers/TwinpointLink"
