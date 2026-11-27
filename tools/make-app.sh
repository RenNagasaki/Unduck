#!/bin/bash
# Builds dist/unduck.app from the release build: Info.plist from Support/Info.plist plus the bundle-only
# keys, the binary, the DuckingCore resource bundle and the localized Info.plist texts.
#
# Signing: ad hoc by default (verify). UNDUCK_SIGN_IDENTITY (a keychain identity name, e.g.
# "Developer ID Application") signs with Hardened Runtime and a secure timestamp; UNDUCK_NOTARY_PROFILE
# (an `xcrun notarytool store-credentials` profile) additionally notarizes and staples, then writes the release
# download unduck-<version>.zip (plus .sha256) next to the app.
# UNDUCK_APP_DIR overrides the output folder (verify builds into .build so dist/ keeps a signed app).
set -euo pipefail

identity="${UNDUCK_SIGN_IDENTITY:-}"
profile="${UNDUCK_NOTARY_PROFILE:-}"
if [[ -n "$profile" && -z "$identity" ]]; then
  echo "make-app: UNDUCK_NOTARY_PROFILE braucht UNDUCK_SIGN_IDENTITY" >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
jobs=$(( $(sysctl -n hw.ncpu) * 8 / 10 )); (( jobs < 1 )) && jobs=1
app="${UNDUCK_APP_DIR:-$root/dist}/unduck.app"

cd "$root"
swift build -c release -j "$jobs" --product unduck
bin="$(swift build -c release --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/unduck" "$app/Contents/MacOS/unduck"
cp -R "$bin/unduck_DuckingCore.bundle" "$app/Contents/Resources/"
for lproj in Support/*.lproj; do cp -R "$lproj" "$app/Contents/Resources/"; done

plist="$app/Contents/Info.plist"
cp Support/Info.plist "$plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
pb "Add :CFBundleExecutable string unduck"
pb "Add :CFBundlePackageType string APPL"
pb "Add :CFBundleInfoDictionaryVersion string 6.0"
pb "Add :LSMinimumSystemVersion string 26.0"
pb "Add :LSUIElement bool true"
plutil -lint -s "$plist"

if [[ -z "$identity" ]]; then
  codesign --force --sign - --timestamp=none "$app"
  codesign --verify --strict "$app"
  echo "make-app: $app (ad hoc)"
  exit 0
fi

codesign --force --sign "$identity" --options runtime --timestamp \
  --entitlements Support/unduck.entitlements "$app"
codesign --verify --strict --deep "$app"

if [[ -n "$profile" ]]; then
  zip="$(dirname "$app")/unduck-notarize.zip"
  ditto -c -k --keepParent "$app" "$zip"
  xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
  rm -f "$zip"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=2 "$app"

  version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$plist")"
  release="$(dirname "$app")/unduck-$version.zip"
  rm -f "$release"
  ditto -c -k --keepParent "$app" "$release"
  (cd "$(dirname "$release")" && shasum -a 256 "$(basename "$release")" > "$(basename "$release").sha256")
  echo "make-app: $release"
fi
echo "make-app: $app (signed${profile:+, notarized})"
