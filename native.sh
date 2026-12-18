#!/bin/bash
# Standalone Mac app. No WebKit, VM image, server, or admin install.
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:---release}"
case "$mode" in
    --release|--test|--debug|--typing) ;;
    *) echo "Usage: ./native.sh [--release|--debug|--test|--typing]" >&2; exit 2 ;;
esac
base="${BUILD_DIR:-$PWD/build/native}"
out="$base/${mode#--}"
app="$out/Twinpoint.app"
if [[ "$mode" == --typing ]]; then app="$out/Twinpoint Typing Check.app"; fi
mkdir -p "$app/Contents/"{MacOS,Helpers,Resources} "$out/Twinpoint.iconset" "$base/cache"
cp Native/Info.plist "$app/Contents/Info.plist"
cp Resources/{Go-LICENSE,Network-Licenses}.txt "$app/Contents/Resources/"
sparkle="$(Tools/prepare-sparkle.sh)"
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
framework=(-F "$sparkle" -framework Sparkle -Xlinker -headerpad_max_install_names
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
archs=("$(uname -m)")
opt=()
link=()
sources=(Sources/{Transport,Board,Room,WindowInput,Internet,WindowInteraction,MacWindow,Overlay}.swift Examples/WindowLab.swift Native/*.swift)
if [[ "$mode" == --test || "$mode" == --typing ]]; then
    opt=(-D NATIVE_TEST -whole-module-optimization -Onone)
    link=(-tags twinpointtest)
    sources+=(Tests/WindowFixture.swift Tests/TypingLab.swift Tests/Native/*.swift)
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.test' "$app/Contents/Info.plist"
    if [[ "$mode" == --typing ]]; then
        opt+=(-D TYPING_TEST)
        /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.typingcheck' \
            -c 'Set :CFBundleName Twinpoint Typing Check' -c 'Set :CFBundleDisplayName Twinpoint Typing Check' \
            "$app/Contents/Info.plist"
    fi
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
    compile "$arch" -parse-as-library ${opt[@]+"${opt[@]}"} "${framework[@]}" "${sources[@]}" -o "$out/app-$arch"
    bins+=("$out/app-$arch")
    goarch="$arch"
    if [[ "$arch" == x86_64 ]]; then goarch=amd64; fi
    CGO_ENABLED=0 GOOS=darwin GOARCH="$goarch" go build -buildvcs=false -trimpath -ldflags="-s -w" \
        ${link[@]+"${link[@]}"} -o "$out/link-$arch" ./cmd/twinpoint-link
    helpers+=("$out/link-$arch")
    if [[ "$mode" == --typing ]]; then
        fixture="$app/Contents/Helpers/Typing Lab.app"
        mkdir -p "$fixture/Contents/MacOS"
        cp Examples/WindowLab.plist "$fixture/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.twinpoint.windows.typinglab' \
            -c 'Set :CFBundleName Typing Lab' -c 'Set :CFBundleDisplayName Typing Lab' \
            "$fixture/Contents/Info.plist"
        compile "$arch" -parse-as-library Tests/TypingLab.swift -o "$fixture/Contents/MacOS/WindowLab"
        codesign --force --sign - --timestamp=none "$fixture"
    elif [[ "$mode" != --test ]]; then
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
    # A viewer loads the same framework from the enclosing signed app.
    install_name_tool -rpath @executable_path/../Frameworks @executable_path/../../../../Frameworks \
        "$contents/MacOS/TwinpointWindow"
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
if [[ "$mode" == --typing ]]; then
    echo "To test, run Tools/check-typing.sh"
elif [[ "$mode" == --test ]]; then
    mkdir -p "$out/screens"
    (cd "$out/screens" && ../Twinpoint.app/Contents/MacOS/Twinpoint "${@:2}")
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
