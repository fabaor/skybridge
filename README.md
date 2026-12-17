🇧🇷 [Versão em Português](README.pt-BR.md)

# Skybridge

*Open-source voice, Chrome & macOS control for AI agents — an open Skydive alternative for macOS, made in Brazil.*

Skybridge lets an AI agent on your Mac **see and use Chrome**, **read and use any Mac app**, and lets **you talk to it with a hotkey**. Three small modules, one installer, no cloud service in the middle: everything runs on your own computer.

| Module | What it does |
|---|---|
| **[Chrome Connector](chrome-connector/README.md)** | A Chrome extension (Manifest V3) plus a local Node.js bridge. The agent lists tabs, opens pages, reads, clicks, fills, types, takes screenshots and runs batches of actions — **only while you keep the extension switched on**. |
| **[Mac Connector + `macax`](mac-connector/README.md)** | Shell/AppleScript scripts and `macax`, a native Swift helper that reads the Accessibility tree of any Mac app in milliseconds: list windows and buttons, press, type, use menus, read text from the screen (OCR), run batches. |
| **[Voice Hotkey ⌥G](voice-hotkey/README.md)** | A menu-bar app: press **⌥G**, speak, press **⌥G** again, and your words are typed into the message field of the app you choose (for example your agent's chat) and sent. **Esc** cancels. By default it reads the reply aloud. |

```mermaid
flowchart LR
  You((You)) -- "⌥G + voice" --> V[Voice Hotkey]
  V -- "text" --> A[AI agent app on your Mac]
  A -- "HTTP 127.0.0.1 + token" --> B[Chrome bridge] --> E[Chrome extension] --> C[(Chrome tabs)]
  A -- "terminal" --> M[Mac Connector / macax] --> X[(Any macOS app)]
```

```
        ⌥G + voice
 you ───────────────► Voice Hotkey ──text──► AI agent app
                                               │        │
                         127.0.0.1 + token ────┘        └──── terminal
                                 ▼                              ▼
                    Chrome bridge → extension → Chrome    macax / scripts → any Mac app
```

## Quick install

Requirements: macOS, [Node.js](https://nodejs.org/) 18 or newer (Chrome Connector), and the Xcode Command Line Tools for `swiftc` (`xcode-select --install`).

```bash
git clone https://github.com/fabaor/skybridge.git
cd skybridge
bash install.sh --locale pt-BR     # or any language code, e.g. en-US, es-ES
```

`install.sh`:

- checks that it is running on macOS, and looks for Node.js and `swiftc`;
- creates a random local token for the Chrome bridge if you don't have one yet (`~/.chrome-conector/token`, readable only by you);
- installs the Chrome bridge as a LaunchAgent that starts at login;
- compiles `macax` and the Voice Hotkey app on your Mac (no binaries in the repository) and puts **Skybridge Voice.app** in `~/Applications`;
- creates `~/.skybridge/voice.json` with the language you chose;
- prints the remaining manual steps in Chrome and a checklist of macOS permissions.

Options: `--no-chrome`, `--no-mac`, `--no-voice` skip a module. To remove everything: `bash uninstall.sh` (add `--purge` to also delete the local token and config).

### Finish in Chrome

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked** and choose `chrome-connector/extensao`.
3. Run `cat ~/.chrome-conector/token`, paste the token in the extension popup, save, and switch it **ON**.

## macOS permissions

In **System Settings → Privacy & Security**:

| Permission | Needed by |
|---|---|
| Microphone | Voice Hotkey |
| Speech Recognition | Voice Hotkey |
| Accessibility (called *Device Control and Data Access* on recent macOS) | Voice Hotkey (type and send), `macax` and `ui.sh` — grant it to the app that runs the commands (your agent app or Terminal) |
| Screen & System Audio Recording | `print.sh`, and `macax` OCR |

## Security model

- **Local only.** The Chrome bridge listens only on `127.0.0.1`. Nothing is exposed to the network or the internet.
- **Token generated on your machine.** Each installation creates its own random token. Whoever has the token can control Chrome while the extension is on, so treat it like a password and never commit or share it. No token is stored in this repository.
- **You hold the switch.** The Chrome extension starts off; when it is off, commands are not executed.
- **No passwords.** Skybridge does not read, store or type passwords, and does not touch the Keychain.
- **Your agent, your rules.** Actions that change something (click, type, send) should happen only with your OK. Agree on that rule with your agent.

## Quick usage

Chrome, from the terminal:

```bash
curl -sS -X POST http://127.0.0.1:8765/cmd \
  -H "X-Token: $(cat ~/.chrome-conector/token)" \
  -H "Content-Type: application/json" \
  -d '{"action":"batch","steps":[{"action":"open_url","url":"https://example.com"},{"action":"read_page"}]}'
```

Mac apps, with `macax`:

```bash
cd mac-connector/nativo
./macax '{"action":"status"}'
./macax --pretty '{"action":"tree","app":"Finder"}'
../print.sh
```

Voice: press **⌥G**, say your request, press **⌥G** again. Change language, hotkey and target app in `~/.skybridge/voice.json`:

```json
{ "locale": "pt-BR", "hotkey": "option+g", "targetApp": "", "submit": true, "speakReplies": true }
```

## iPhone (optional)

See [docs/iphone-shortcut.md](docs/iphone-shortcut.md) for a short guide to starting a voice chat with your assistant from the iPhone using Shortcuts and Vocal Shortcuts.

## Status

- Chrome Connector 0.5.0 and Mac Connector with `macax` 0.2.1 come from the previously published projects [chrome-conector](https://github.com/fabaor/chrome-conector) and [mac-conector](https://github.com/fabaor/mac-conector).
- The Voice Hotkey is adapted from the tested GrokBot Voz app and generalized for any language and target app.

## Author

**Fabio Rieger** — made in Brazil.

## License

[MIT](LICENSE) © 2026 Fabio Rieger
