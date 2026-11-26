#!/bin/bash
# Builds dist/unduck.app from the release build: Info.plist from Support/Info.plist plus the bundle-only
# keys, the binary and the DuckingCore resource bundle. Signed ad hoc only; Developer ID follows in M4.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
jobs=$(( $(sysctl -n hw.ncpu) * 8 / 10 )); (( jobs < 1 )) && jobs=1
app="$root/dist/unduck.app"

cd "$root"
swift build -c release -j "$jobs" --product unduck
bin="$(swift build -c release --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/unduck" "$app/Contents/MacOS/unduck"
cp -R "$bin/unduck_DuckingCore.bundle" "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
cp Support/Info.plist "$plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
pb "Add :CFBundleExecutable string unduck"
pb "Add :CFBundlePackageType string APPL"
pb "Add :CFBundleInfoDictionaryVersion string 6.0"
pb "Add :LSMinimumSystemVersion string 26.0"
pb "Add :LSUIElement bool true"
plutil -lint -s "$plist"

codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "make-app: $app"
