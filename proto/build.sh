#!/usr/bin/env bash
# Builds each prototype together with AudioCommon.swift (top-level code must live in main.swift).
set -euo pipefail
cd "$(dirname "$0")"
clang -Wall -Wextra -O2 -o 01-duck 01-duck.c -framework CoreAudio -framework CoreFoundation
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for tool in "$@"; do
  mkdir -p "$tmp/$tool"
  cp "$tool.swift" "$tmp/$tool/main.swift"
  swiftc -O -o "$tool" AudioCommon.swift "$tmp/$tool/main.swift" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist
done
