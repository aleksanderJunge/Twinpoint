#!/bin/bash
# v4 is the default. Preserve the 0.3 board and virtual desk build options.
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
    ""|--debug|--release|--test) exec ./native.sh "$@" ;;
    --classic|--lite|--universal|--ui-test) ;;
    *) echo "Use ./build.sh [--release|--debug|--test] or --classic for 0.3." >&2; exit 2 ;;
esac
out="${BUILD_DIR:-$PWD/build}"
app="$out/Twinpoint.app"
mkdir -p "$out/cache" "$out/Twinpoint.iconset" "$app/Contents/MacOS" "$app/Contents/Resources/UI" "$app/Contents/Helpers"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/UI/{index.html,style.css,app.js,bridge.js} "$app/Contents/Resources/UI/"
cp Resources/Go-LICENSE.txt Resources/Network-Licenses.txt "$app/Contents/Resources/"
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
linkopts=()
if [[ "${1:-}" = "--universal" || "${1:-}" = "--lite" ]]; then archs=(arm64 x86_64); fi
if [[ "${1:-}" = "--ui-test" ]]; then
    extra=(Tests/Interface.swift Tests/WindowFixture.swift Examples/WindowLab.swift)
    opts=(-D UITEST)
    linkopts=(-tags twinpointtest)
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.tests' "$app/Contents/Info.plist"
fi
compile() {
    swiftc -target "$1-apple-macos15.2" -module-cache-path "$out/cache" "${@:2}"
}
compile "$native" Resources/Icon.swift -o "$out/draw-icon"
"$out/draw-icon" "$out/Twinpoint.iconset" "$app/Contents/Resources/Twinpoint.icns"
bins=()
helpers=()
for arch in "${archs[@]}"; do
    compile "$arch" "${opts[@]}" Sources/*.swift ${extra[@]+"${extra[@]}"} -o "$out/Twinpoint-$arch"
    bins+=("$out/Twinpoint-$arch")
    goarch="$arch"
    if [[ "$arch" = x86_64 ]]; then goarch=amd64; fi
    CGO_ENABLED=0 GOOS=darwin GOARCH="$goarch" go build -buildvcs=false -trimpath -ldflags="-s -w" \
        ${linkopts[@]+"${linkopts[@]}"} -o "$out/Link-$arch" ./cmd/twinpoint-link
    helpers+=("$out/Link-$arch")
done
lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Twinpoint"
lipo -create "${helpers[@]}" -output "$app/Contents/Helpers/TwinpointLink"
codesign --force --sign - --timestamp=none --identifier local.twinpoint.peer "$app/Contents/Helpers/TwinpointLink"
if [[ "${1:-}" = "--lite" ]]; then
    codesign --force --sign - --timestamp=none "$app"
else
    codesign --force --sign - --timestamp=none --entitlements Virtual/VM.entitlements "$app"
fi
codesign --verify --strict --deep "$app"
if [[ "${1:-}" != "--ui-test" ]]; then
    lab="$out/Window Lab.app"
    mkdir -p "$lab/Contents/MacOS"
    cp Examples/WindowLab.plist "$lab/Contents/Info.plist"
    labels=()
    for arch in "${archs[@]}"; do
        compile "$arch" -parse-as-library -D WINDOW_LAB -O Examples/WindowLab.swift -o "$out/Lab-$arch"
        labels+=("$out/Lab-$arch")
    done
    lipo -create "${labels[@]}" -output "$lab/Contents/MacOS/WindowLab"
    codesign --force --sign - --timestamp=none "$lab"
    codesign --verify --strict "$lab"
fi
echo "$app"
