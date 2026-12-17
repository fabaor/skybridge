#!/bin/bash
# Skybridge uninstaller for macOS.
# Usage: ./uninstall.sh [--purge]    (--purge also deletes the local token and ~/.skybridge config)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
LA_DIR="$HOME/Library/LaunchAgents"
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Skybridge only runs on macOS." >&2; exit 1
fi

for label in com.skybridge.chrome-connector com.skybridge.voice; do
  launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1 || launchctl unload "$LA_DIR/$label.plist" >/dev/null 2>&1 || true
  rm -f "$LA_DIR/$label.plist"
  echo "removed LaunchAgent $label"
done
pkill -x SkybridgeVoice >/dev/null 2>&1 || true

rm -rf "$HOME/Applications/Skybridge Voice.app" "$ROOT/voice-hotkey/build"
rm -f "$ROOT/mac-connector/nativo/macax"
echo "removed Skybridge Voice.app and compiled binaries"

if [ "$PURGE" = 1 ]; then
  rm -f "$HOME/.chrome-conector/token"
  rmdir "$HOME/.chrome-conector" 2>/dev/null || true
  rm -rf "$HOME/.skybridge" "$HOME/.skybridge-tmp"
  echo "removed local token and config"
else
  echo "kept ~/.chrome-conector/token and ~/.skybridge (use --purge to delete them)"
fi

echo "In Chrome, remove the extension at chrome://extensions. Then delete this folder if you want."
