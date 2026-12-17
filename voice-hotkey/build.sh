#!/bin/bash
# Builds "Skybridge Voice.app" from SkybridgeVoice.swift (ad-hoc signature).
# Usage: ./build.sh [output-dir]      (default: this folder)
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$DIR}"
APP="$OUT/Skybridge Voice.app"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install the Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 "$DIR/SkybridgeVoice.swift" -o "$APP/Contents/MacOS/SkybridgeVoice"
codesign --force -s - --identifier com.skybridge.voice "$APP"

echo "$APP"
