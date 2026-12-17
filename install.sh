#!/bin/bash
# Skybridge installer for macOS.
# Usage: ./install.sh [--locale en-US|pt-BR|...] [--no-voice] [--no-chrome] [--no-mac]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
LA_DIR="$HOME/Library/LaunchAgents"
LOG_DIR="$HOME/Library/Logs"
CONF_DIR="$HOME/.skybridge"
APPS_DIR="$HOME/Applications"
CHROME_LABEL="com.skybridge.chrome-connector"
VOICE_LABEL="com.skybridge.voice"
LOCALE="en-US"
DO_CHROME=1; DO_MAC=1; DO_VOICE=1

while [ $# -gt 0 ]; do
  case "$1" in
    --locale) LOCALE="${2:-}"; shift 2 ;;
    --locale=*) LOCALE="${1#*=}"; shift ;;
    --no-voice) DO_VOICE=0; shift ;;
    --no-chrome) DO_CHROME=0; shift ;;
    --no-mac) DO_MAC=0; shift ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Skybridge only installs on macOS." >&2; exit 1
fi

xml_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

load_agent() { # label plist
  launchctl bootout "gui/$(id -u)/$1" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/$(id -u)" "$2" 2>/dev/null || launchctl load "$2"
}

mkdir -p "$LA_DIR" "$LOG_DIR" "$CONF_DIR"
chmod +x "$ROOT/install.sh" "$ROOT/uninstall.sh" "$ROOT"/mac-connector/*.sh "$ROOT/voice-hotkey/build.sh"
chmod 700 "$CONF_DIR"

# ---------- Chrome Connector ----------
if [ "$DO_CHROME" = 1 ]; then
  say "== Chrome Connector"
  if ! command -v node >/dev/null 2>&1; then
    warn "Node.js not found (https://nodejs.org, version 18+). Skipping the Chrome bridge."
  else
    NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
    if [ "$NODE_MAJOR" -lt 18 ]; then warn "Node.js $NODE_MAJOR is too old (need 18+). Skipping the Chrome bridge."; fi
    if [ "$NODE_MAJOR" -ge 18 ]; then
      NODE_BIN="$(command -v node)"
      (cd "$ROOT/chrome-connector" && node scripts/extract-icons.js >/dev/null)
      TOKEN_DIR="$HOME/.chrome-conector"
      if [ -s "$TOKEN_DIR/token" ]; then
        say "   local token already exists (kept)"
      else
        mkdir -p "$TOKEN_DIR"; chmod 700 "$TOKEN_DIR"
        ( umask 077; node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))' > "$TOKEN_DIR/token" )
        chmod 600 "$TOKEN_DIR/token"
        say "   new random token created in ~/.chrome-conector/token"
      fi
      PLIST="$LA_DIR/$CHROME_LABEL.plist"
      cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$CHROME_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$(xml_escape "$NODE_BIN")</string>
    <string>$(xml_escape "$ROOT/chrome-connector/bridge.js")</string>
  </array>
  <key>WorkingDirectory</key>
  <string>$(xml_escape "$ROOT/chrome-connector")</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$(xml_escape "$LOG_DIR/skybridge-chrome-bridge.log")</string>
  <key>StandardErrorPath</key>
  <string>$(xml_escape "$LOG_DIR/skybridge-chrome-bridge.log")</string>
</dict>
</plist>
PL
      load_agent "$CHROME_LABEL" "$PLIST"
      say "   bridge installed as LaunchAgent $CHROME_LABEL (listens on 127.0.0.1:8765)"
    fi
  fi
fi

# ---------- Mac Connector + macax ----------
if [ "$DO_MAC" = 1 ]; then
  say "== Mac Connector"
    if command -v swiftc >/dev/null 2>&1; then
    (cd "$ROOT/mac-connector/nativo" && swiftc -O -swift-version 5 macax.swift -o macax)
    say "   macax compiled: mac-connector/nativo/macax"
  else
    warn "swiftc not found. Install the Xcode Command Line Tools (xcode-select --install) and run ./install.sh again to build macax."
  fi
fi

# ---------- Voice Hotkey ----------
if [ "$DO_VOICE" = 1 ]; then
  say "== Voice Hotkey"
  if ! command -v swiftc >/dev/null 2>&1; then
    warn "swiftc not found. Skipping the voice app."
  else
    launchctl bootout "gui/$(id -u)/$VOICE_LABEL" >/dev/null 2>&1 || true
    pkill -x SkybridgeVoice >/dev/null 2>&1 || true
    mkdir -p "$APPS_DIR"
    bash "$ROOT/voice-hotkey/build.sh" "$ROOT/voice-hotkey/build" >/dev/null
    rm -rf "$APPS_DIR/Skybridge Voice.app"
    cp -R "$ROOT/voice-hotkey/build/Skybridge Voice.app" "$APPS_DIR/"
    CFG="$CONF_DIR/voice.json"
    if [ ! -f "$CFG" ]; then
      cat > "$CFG" <<CFG
{
  "locale": "$LOCALE",
  "hotkey": "option+g",
  "targetApp": "",
  "targetName": "the assistant",
  "promptRole": "AXTextArea",
  "promptDescription": "Prompt",
  "submit": true,
  "speakReplies": true,
  "replyMode": "auto"
}
CFG
      say "   config created: ~/.skybridge/voice.json (locale $LOCALE)"
    else
      say "   config already exists (kept): ~/.skybridge/voice.json"
    fi
    PLIST="$LA_DIR/$VOICE_LABEL.plist"
    cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$VOICE_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-a</string>
    <string>$(xml_escape "$APPS_DIR/Skybridge Voice.app")</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$(xml_escape "$LOG_DIR/skybridge-voice.log")</string>
  <key>StandardErrorPath</key>
  <string>$(xml_escape "$LOG_DIR/skybridge-voice.log")</string>
</dict>
</plist>
PL
    load_agent "$VOICE_LABEL" "$PLIST"
    say "   installed: ~/Applications/Skybridge Voice.app (starts at login)"
  fi
fi

cat <<'END'

== Finish in Chrome (Chrome Connector)
  1. Open chrome://extensions and turn on Developer mode.
  2. Click "Load unpacked" and choose the folder chrome-connector/extensao.
  3. Show the local token with:  cat ~/.chrome-conector/token
     Paste it in the extension popup, save, and turn the extension ON.
  Keep the token private: anyone with it can control Chrome while the extension is on.
  Note: the bridge log may contain the token (the bridge prints it at startup). Don't share that log.

== macOS permissions (System Settings → Privacy & Security)
  [ ] Microphone ...................... Skybridge Voice
  [ ] Speech Recognition .............. Skybridge Voice
  [ ] Accessibility / Device Control .. Skybridge Voice, and the app that runs Mac Connector commands (your agent app or Terminal)
  [ ] Screen & System Audio Recording . the app that runs print.sh or macax ocr
  macOS asks for Microphone, Speech Recognition and Accessibility the first time Skybridge Voice opens.

== Voice Hotkey
  Press ⌥G, speak, press ⌥G again to send. Esc cancels.
  Esc cancels while listening; while a reply is read aloud, Esc stops the voice.
  Set the target app (bundle id or name) and language in ~/.skybridge/voice.json, then "Reload config" in the menu-bar menu.

To remove everything: ./uninstall.sh
END
