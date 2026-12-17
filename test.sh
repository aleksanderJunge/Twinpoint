#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${BUILD_DIR:-$(mktemp -d)}"
mkdir -p "$out"
swiftc -target "$(uname -m)-apple-macos15.2" -module-cache-path "$out/cache" \
  Sources/Transport.swift Sources/Room.swift Sources/Board.swift Sources/WindowInput.swift Tests/main.swift -o "$out/room-tests"
"$out/room-tests" "$@"
