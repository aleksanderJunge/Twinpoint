#!/bin/bash
# Pin the upstream binary archive. Extract the SDK and release tools from
# verified bytes into a fresh build directory before compiling or signing.
set -euo pipefail
cd "$(dirname "$0")/.."
v=2.11.0
sha=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
mkdir -p build/vendor
archive="$PWD/build/vendor/Sparkle-$v.tar.xz"
if [[ ! -f "$archive" ]]; then
    download="$(mktemp "$PWD/build/vendor/download.XXXXXXXX")"
    curl --fail --silent --show-error --location --retry 3 --max-time 180 \
        --proto '=https' --proto-redir '=https' \
        "https://github.com/sparkle-project/Sparkle/releases/download/$v/Sparkle-$v.tar.xz" -o "$download"
    echo "$sha  $download" | shasum -a 256 -c - >&2
    mv "$download" "$archive"
fi
echo "$sha  $archive" | shasum -a 256 -c - >&2
dest="$(mktemp -d "$PWD/build/vendor/verified.XXXXXXXX")"
tar -xJf "$archive" -C "$dest" ./Sparkle.framework ./LICENSE ./bin/sign_update ./bin/generate_appcast ./bin/generate_keys
for file in "$dest/Sparkle.framework" "$dest"/bin/*; do
    codesign --verify --deep --strict "$file"
done
printf '%s\n' "$dest"
