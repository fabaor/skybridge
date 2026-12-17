🇧🇷 [Versão em Português](README.pt-BR.md)

# Skybridge · Voice Hotkey

Part of [Skybridge](../README.md).

A macOS menu-bar app: press a hotkey (default **⌥G**), speak, press **⌥G** again (or the **Send** button), and the transcribed text is typed into the message field of the target app (for example your AI agent's chat) and sent. **Esc** (or **Cancel**) discards it without sending. By default, new replies from the target app are read aloud; **Esc** stops the voice.

It is adapted from the GrokBot Voz app, which was tested on macOS, and generalized so you can choose the language, the hotkey and the target app.

## How it works

1. The hotkey is registered globally with Carbon (`RegisterEventHotKey`), which needs no permission. **Esc** is registered only while listening or while a reply is being read, so it doesn't take Esc away from other apps the rest of the time.
2. A small floating panel shows "Listening…" and the live transcription, with Send and Cancel buttons.
3. Speech is recognized with Apple's **Speech** framework, on the device when the language supports it, with punctuation when available.
4. When you stop, the app waits for the final transcription (up to 2.5 s).
5. Delivery uses Accessibility: it brings the target app to the front, finds its message field (by default an `AXTextArea` described as "Prompt"), checks that the field is empty, focuses it, types the text with keyboard events sent to that app, and checks that the text arrived complete. Then it presses **Return** and checks that the field became empty.
   - If the field already has text, it is left untouched.
   - If delivery fails, the text is copied to the clipboard so you can paste it with ⌘V.
6. Replies: the app notes the messages already on screen before sending, then watches the target window for up to 10 minutes. A new reply is read aloud (macOS voice for your language) once its text stops changing between two checks.

## Build

Needs `swiftc` (Xcode Command Line Tools: `xcode-select --install`) and macOS 13 or newer.

```bash
./build.sh                 # creates "./Skybridge Voice.app" here
open "Skybridge Voice.app"
```

`install.sh` at the root of the repository builds it, puts it in `~/Applications` and starts it at login.

## Configuration

`~/.skybridge/voice.json` (see [`voice.example.json`](voice.example.json)):

| key | default | meaning |
|---|---|---|
| `locale` | `"en-US"` | recognition and voice language, e.g. `"pt-BR"`, `"es-ES"`, `"fr-FR"` |
| `hotkey` | `"option+g"` | modifiers `option`, `cmd`, `ctrl`, `shift` + a letter, digit, `space`, `return` or `f1`–`f12` |
| `targetApp` | `""` | bundle id (preferred) or name of the app that receives the text; empty = the app in front when dictation starts |
| `targetName` | `"the assistant"` | name shown in the panel and menu |
| `promptRole` | `"AXTextArea"` | Accessibility role of the message field |
| `promptDescription` | `"Prompt"` | Accessibility description of the message field; empty = any element with `promptRole` |
| `submit` | `true` | press Return after typing ("Send automatically") |
| `speakReplies` | `true` | read new replies aloud ("Read the reply aloud") |
| `replyMode` | `"auto"` | `articles`: chat messages exposed as `AXDocumentArticle` with a time at the end of the title; `text`: visible text; `auto`: articles if found, otherwise text |
| `userLabels` | `["Você", "You"]` | in `articles` mode, authors that are you, not the bot |
| `userLabelPrefixes` | `["Enviou mensagem", "Mensagem de"]` | same, by prefix |
| `uiLanguage` | `""` | panel language, `pt` or `en`; empty = based on `locale` |

The menu-bar menu has switches for **Send automatically** and **Read the reply aloud**; they override `submit` and `speakReplies` until you choose **Reload config**.

To find the bundle id of an app: `osascript -e 'id of app "App Name"'`. To see how an app exposes its message field and messages, use the Mac Connector's `macax` (`tree` action).

## Command-line test modes

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --version
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --transcrever audio.aiff
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --entregar "text" --limpar    # types, checks, then clears
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --mensagens
```

`--entregar` and `--mensagens` act on the target app, so use them only when you mean to.

## macOS permissions

macOS asks on first launch. If needed, turn them on in **System Settings → Privacy & Security**:

- **Microphone**
- **Speech Recognition**
- **Accessibility** (called *Device Control and Data Access* on recent macOS) — needed to find the message field, type and send.

After rebuilding the app, macOS may ask for Accessibility again.

## Logs

`~/Library/Logs/skybridge-voice.log`. The log never contains the dictated text, only its length.

## License

[MIT](../LICENSE)
