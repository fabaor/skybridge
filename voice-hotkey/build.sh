#!/bin/bash
# Builds "Skybridge Voice.app" from SkybridgeVoice.swift.
# Signs with the code-signing identity in CODESIGN_IDENTITY, or with a local identity named
# "Skybridge Voice Local" if the keychain has one (even if self-signed and not trusted);
# otherwise uses an ad-hoc signature.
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
ID="${CODESIGN_IDENTITY:-}"
if [ -z "$ID" ] && security find-identity -p codesigning 2>/dev/null | grep -q '"Skybridge Voice Local"'; then
  ID="Skybridge Voice Local"
fi
if [ -n "$ID" ] && codesign --force --deep --sign "$ID" --identifier com.skybridge.voice "$APP" 2>/dev/null; then
  echo "signed with: $ID"
else
  [ -n "$ID" ] && echo "could not sign with '$ID'; using ad-hoc signature" >&2
  codesign --force -s - --identifier com.skybridge.voice "$APP"
  echo "signed with: ad-hoc"
fi

echo "$APP"
