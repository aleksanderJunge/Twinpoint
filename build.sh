#!/bin/bash
# Build from the local Swift source and the preassembled offline guest.
set -eu
cd "$(dirname "$0")"
out="${BUILD_DIR:-$PWD/build}"
app="$out/Twinpoint.app"
mkdir -p "$out/cache" "$out/Twinpoint.iconset" "$app/Contents/MacOS" "$app/Contents/Resources/UI"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/UI/{index.html,style.css,app.js,bridge.js} "$app/Contents/Resources/UI/"
guest="${GUEST_DIR:-$PWD/Virtual/system}"
if [[ "${1:-}" = "--lite" ]]; then
    if [[ -d "$app/Contents/Resources/Virtual" ]]; then
        echo "Use a separate BUILD_DIR for a lightweight build." >&2
        exit 1
    fi
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.lite' "$app/Contents/Info.plist"
elif [[ -f "$guest/Image" && -f "$guest/Guest.gz" ]]; then
    mkdir -p "$app/Contents/Resources/Virtual"
    cp "$guest/Image" "$guest/Guest.gz" "$app/Contents/Resources/Virtual/"
else
    echo "No guest image found. See Virtual/README.md to build the full version." >&2
    exit 1
fi
native="$(uname -m)"
archs=("$native")
extra=()
opts=(-O -whole-module-optimization)
if [[ "${1:-}" = "--universal" || "${1:-}" = "--lite" ]]; then archs=(arm64 x86_64); fi
if [[ "${1:-}" = "--ui-test" ]]; then
    extra=(Tests/Interface.swift)
    opts=(-D UITEST)
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.tests' "$app/Contents/Info.plist"
fi
compile() {
    swiftc -target "$1-apple-macos15.2" -module-cache-path "$out/cache" "${@:2}"
}
compile "$native" Resources/Icon.swift -o "$out/draw-icon"
"$out/draw-icon" "$out/Twinpoint.iconset" "$app/Contents/Resources/Twinpoint.icns"
bins=()
for arch in "${archs[@]}"; do
    compile "$arch" "${opts[@]}" Sources/*.swift ${extra[@]+"${extra[@]}"} -o "$out/Twinpoint-$arch"
    bins+=("$out/Twinpoint-$arch")
done
lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Twinpoint"
if [[ "${1:-}" = "--lite" ]]; then
    codesign --force --sign - --timestamp=none "$app"
else
    codesign --force --sign - --timestamp=none --entitlements Virtual/VM.entitlements "$app"
fi
codesign --verify --strict "$app"
echo "$app"
