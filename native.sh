#!/bin/bash
# Standalone Mac app. No WebKit, VM image, server, or admin install.
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:---release}"
case "$mode" in
    --release|--test|--debug) ;;
    *) echo "Usage: ./native.sh [--release|--debug|--test]" >&2; exit 2 ;;
esac
base="${BUILD_DIR:-$PWD/build/native}"
out="$base/${mode#--}"
app="$out/Twinpoint.app"
mkdir -p "$app/Contents/"{MacOS,Helpers,Resources} "$out/Twinpoint.iconset" "$base/cache"
cp Native/Info.plist "$app/Contents/Info.plist"
cp Resources/{Go-LICENSE,Network-Licenses}.txt "$app/Contents/Resources/"
archs=("$(uname -m)")
opt=()
link=()
sources=(Sources/{Transport,Board,Room,WindowInput,Internet,WindowInteraction,MacWindow,Overlay}.swift Examples/WindowLab.swift Native/*.swift)
if [[ "$mode" == --test ]]; then
    opt=(-D NATIVE_TEST)
    link=(-tags twinpointtest)
    sources+=(Tests/WindowFixture.swift Tests/Native/*.swift)
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.test' "$app/Contents/Info.plist"
elif [[ "$mode" == --release ]]; then
    archs=(arm64 x86_64)
    opt=(-O -whole-module-optimization)
else
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.debug' "$app/Contents/Info.plist"
fi
compile() {
    swiftc -target "$1-apple-macos15.2" -module-cache-path "$base/cache" "${@:2}"
}
compile "$(uname -m)" Resources/Icon.swift -o "$out/icon"
"$out/icon" "$out/Twinpoint.iconset" "$app/Contents/Resources/Twinpoint.icns"
bins=()
helpers=()
labs=()
for arch in "${archs[@]}"; do
    compile "$arch" -parse-as-library ${opt[@]+"${opt[@]}"} "${sources[@]}" -o "$out/app-$arch"
    bins+=("$out/app-$arch")
    goarch="$arch"
    if [[ "$arch" == x86_64 ]]; then goarch=amd64; fi
    CGO_ENABLED=0 GOOS=darwin GOARCH="$goarch" go build -buildvcs=false -trimpath -ldflags="-s -w" \
        ${link[@]+"${link[@]}"} -o "$out/link-$arch" ./cmd/twinpoint-link
    helpers+=("$out/link-$arch")
    if [[ "$mode" != --test ]]; then
        compile "$arch" -parse-as-library -D WINDOW_LAB -O Examples/WindowLab.swift -o "$out/lab-$arch"
        labs+=("$out/lab-$arch")
    fi
done
lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Twinpoint"
lipo -create "${helpers[@]}" -output "$app/Contents/Helpers/TwinpointLink"
codesign --force --sign - --timestamp=none --identifier local.twinpoint.windows.peer "$app/Contents/Helpers/TwinpointLink"
# Dock tiles belong to apps. Give each simultaneously open document a
# fixed identity at build time. No bundles are created or changed at runtime.
identity="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")"
for slot in 1 2 3 4 5 6; do
    viewer="$app/Contents/Helpers/Twinpoint Window $slot.app"
    contents="$viewer/Contents"
    mkdir -p "$contents/MacOS" "$contents/Resources"
    cp "$app/Contents/MacOS/Twinpoint" "$contents/MacOS/TwinpointWindow"
    cp "$app/Contents/Resources/Twinpoint.icns" "$contents/Resources/"
    cp "$app/Contents/Info.plist" "$contents/Info.plist"
    /usr/libexec/PlistBuddy \
        -c "Set :CFBundleIdentifier $identity.viewer$slot" \
        -c "Set :CFBundleExecutable TwinpointWindow" \
        -c "Set :CFBundleName Twinpoint Window $slot" \
        -c "Set :CFBundleDisplayName Twinpoint Window $slot" \
        -c "Add :TwinpointWindowSlot integer $slot" \
        -c "Delete :NSLocalNetworkUsageDescription" \
        -c "Delete :NSScreenCaptureUsageDescription" "$contents/Info.plist"
    codesign --force --sign - --timestamp=none "$viewer"
done
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
if [[ "$mode" == --test ]]; then
    mkdir -p "$out/screens"
    (cd "$out/screens" && ../Twinpoint.app/Contents/MacOS/Twinpoint)
else
    lab="$out/Window Lab.app"
    mkdir -p "$lab/Contents/MacOS"
    cp Examples/WindowLab.plist "$lab/Contents/Info.plist"
    for key in CFBundleShortVersionString CFBundleVersion; do
        value="$(/usr/libexec/PlistBuddy -c "Print :$key" "$app/Contents/Info.plist")"
        /usr/libexec/PlistBuddy -c "Set :$key $value" "$lab/Contents/Info.plist"
    done
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.lab' "$lab/Contents/Info.plist"
    lipo -create "${labs[@]}" -output "$lab/Contents/MacOS/WindowLab"
    codesign --force --sign - --timestamp=none "$lab"
    codesign --verify --deep --strict "$lab"
    echo "$app"
fi
