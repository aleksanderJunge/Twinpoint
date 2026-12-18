#!/bin/bash
# Launch just the signed test bundle. A denial or missing permission is a
# failed test, never a skip. Do not grant Terminal or a shell Accessibility.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${BUILD_DIR:-$PWD/build/native}/typing"
app="$out/Twinpoint Typing Check.app"
[[ -d "$app" ]] || ./native.sh --typing
codesign --verify --deep --strict "$app"
logs="$(mktemp -d)"
open -n -W --stdout "$logs/result.log" --stderr "$logs/errors.log" "$app" --args "$@"
mv "$logs/result.log" "$logs/errors.log" "$out/"
rmdir "$logs"
cat "$out/result.log"
grep -q '^PASS — cross-process typing verified$' "$out/result.log"
