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

## Voice routing and reply reading (v0.3.0)

### Talk to another chat

If the target app has several chats (for example several agents) and a quick-switch shortcut (default **⌘K**), you can say which chat gets the message:

- **Name at the start:** "Research, summarize this paper", "Support: what's the status?"
- **With a verb:** "tell Research ...", "ask Support ...", "switch to Research", and in Portuguese "fala pro Research ...", "fala para o Research ...", "manda pro Support ...", "pergunta pro Assistant ...", "avisa o Research ...", "chama o Support ...".
- **Only switch chat:** "switch to Research", "troca pro Research", "abre o Support", or just the name ("Research"). The chat opens and nothing is sent.
- **Free wording:** greetings and polite requests can come before the command, alone or stacked: "hi", "hello", "hey", "please", "can you", "could you", "i want to" (and in Portuguese "olá", "oi", "bom dia", "por favor", "você consegue", "quero", "preciso"...). They are dropped only when a valid routing command follows; otherwise the sentence is sent unchanged. E.g. "Hi, can you switch to Research" switches to Research; "hi, open the browser" is sent as is.
- **Verbs:** imperative or infinitive, with or without a preposition ("pro", "pra", "para o/a", "com o/a", "no", "na", "ao", "o", "a"). Conversation: "fala/falar", "conversa/conversar", "manda/mandar", "envia/enviar", "pergunta/perguntar", "avisa/avisar", "chama/chamar", "diz/dizer", "pede/pedir". Switching: "troca/trocar", "muda/mudar", "passa/passar" (they accept names not in the list if `allowDynamicTargets`), and "vai/ir", "abre/abrir", "entra/entrar", "coloca/colocar", which only route to names in the list, so ordinary requests like "open the browser" are not routed by mistake. "vai", "ir", "entra", "entrar", "coloca" and "colocar" need a preposition before the name. In English: "tell", "ask", "send to", "talk to", "switch to", "go to" and "open" (the last two only for names in the list).
- **Spoken modifiers** ("silent", "read aloud"...) work together with these openings and verbs, including between the opening and the command ("hi, silent, switch to Research").

Recognition ignores case and accents, and the name only matches as a whole word at the start ("Researchers" does not trigger "Research"). The prefix is removed: the chat receives only the message.

To switch, the app brings the target app to the front, presses the switch shortcut, waits `openPaletteDelayMs`, types the route's `query`, waits `queryDelayMs`, presses Return, waits `selectResultDelayMs`, and then delivers the message the usual way. The panel shows "→ Research". If switching fails, the message is copied (⌘V) and is not sent to the wrong chat.

With `allowDynamicTargets: true`, "tell <name>" and "switch to <name>" also work for names not in the list: the spoken name is used up to the first comma (or the first word, if there is no comma). "abre o ..." only works for names in the list, because it is common in ordinary requests.

Without the `routing` block in `voice.json`, nothing changes: everything goes to the open chat, as in v0.2.0.

### Spoken or silent replies

`replyReadMode` chooses when replies are read aloud:

| value | behavior |
|---|---|
| `next_only` | reads only the next reply, then stops |
| `window` | reads new replies for up to 10 minutes (v0.2.0 behavior) |
| `off` | silent |

If `replyReadMode` is missing, the v0.2.0 behavior applies: `window` when `speakReplies` is `true`, `off` when it is `false`.

The menu-bar menu has **Reply reading** with the three options; the choice lasts until **Reload config**.

While speaking, you can change just that reply, at the start or the end of the sentence:

- **Silent:** "silent", "no voice", "sem voz", "silencioso", "no mudo", "não lê". E.g. "what's tomorrow's forecast, silent".
- **Spoken:** "speak", "read aloud", "com voz", "lê pra mim", "em voz alta". E.g. "read aloud, what's tomorrow's forecast". Works even in silent mode (reads only the next reply).

These words are removed before sending. A route can set `"speak": true` or `"speak": false` as that chat's default; a spoken modifier overrides the route, and the route overrides the mode.

### Send automatically after silence

With `"autoSendSilenceSeconds": 3`, after speaking you don't need to press the hotkey again: the app sends by itself when the transcription stays unchanged for 3 seconds. The countdown only starts after some text has been recognized, so you can press ⌥G and think before speaking. Each newly recognized piece restarts the countdown. Pressing the hotkey sends immediately, and Esc cancels; in both cases the countdown is cancelled, so nothing is sent twice. Automatic sending goes through the same flow as manual sending, including routing and spoken modifiers.

The menu-bar menu has **Send automatically after 3s of silence** (showing the configured seconds) to turn it on or off without editing the JSON; if the JSON sets no value, turning it on from the menu uses 3 seconds. The choice lasts until **Reload config**. The startup log shows `autoSend=3s` or `autoSend=off`, and each automatic send writes `envio automático após 3s de silêncio`.

### Continuous conversation

With `"continuousConversation": true`, press ⌥G once and talk without pressing it again between turns. The panel shows "Continuous · Esc ends". Each turn is sent after the silence (`autoSendSilenceSeconds`; if off, 3 seconds during continuous conversation), with routing and spoken modifiers.

- If it only switched chat, the microphone reopens by itself after about 0.8 s.
- If the reply will be read aloud, the microphone stays off while the bot answers and while the Mac reads; about 0.8 s after the reading ends, it reopens. If no reply is read within 120 s, it reopens anyway.
- If the reply is silent ("silent" or silent mode), the app waits until the reply arrives and stops changing (or up to 45 s), then reopens the microphone.

To end: press **Esc** (while listening, waiting or reading), say "end conversation", "stop listening", "encerrar conversa", "parar de ouvir" or "chega por hoje" (that text is not sent), or uncheck **Continuous conversation** in the menu-bar menu. During continuous conversation, Esc is reserved for ending it.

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
| `speakReplies` | `true` | read new replies aloud (used when `replyReadMode` is missing) |
| `replyMode` | `"auto"` | `articles`: chat messages exposed as `AXDocumentArticle` with a time at the end of the title; `text`: visible text; `auto`: articles if found, otherwise text |
| `userLabels` | `["Você", "You"]` | in `articles` mode, authors that are you, not the bot |
| `userLabelPrefixes` | `["Enviou mensagem", "Mensagem de"]` | same, by prefix |
| `uiLanguage` | `""` | panel language, `pt` or `en`; empty = based on `locale` |
| `replyReadMode` | (v0.2.0) | `next_only`, `window` or `off` (see below). Without the key: `window` if `speakReplies`, otherwise `off` |
| `routing` | (absent) | optional voice routing block (see below). Without the block, routing is off |
| `autoSendSilenceSeconds` | `0` | sends automatically after this long without a new transcription (e.g. `3` = 3 seconds). `0` or missing = off |
| `continuousConversation` | `false` | continuous conversation: after ⌥G, listens again by itself after each reply, until Esc or an end phrase |

`routing` block:

| key | default | meaning |
|---|---|---|
| `enabled` | `true` | turns routing on (a present block already turns it on) |
| `switchShortcut` | `"cmd+k"` | quick-switch shortcut of the target app |
| `openPaletteDelayMs` | `260` | wait after the shortcut, before typing the search |
| `queryDelayMs` | `250` | wait after typing the search, before Return |
| `selectResultDelayMs` | `420` | wait after Return, for the chat to open |
| `allowDynamicTargets` | `true` | accept "tell <name>" for names not in the list |
| `routes` | `[]` | list of chats: `name` (spoken and displayed name), `query` (text typed in the search; empty = `name`), `aliases` (other ways to say it), `speak` (`true`, `false` or `null`) |

To check how a sentence would be understood, without touching any app:

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --analisar "Research, summarize this paper, silent"
```

The menu-bar menu has a switch for **Send automatically** and the **Reply reading** submenu; they override `submit`, `speakReplies` and `replyReadMode` until you choose **Reload config**.

To find the bundle id of an app: `osascript -e 'id of app "App Name"'`. To see how an app exposes its message field and messages, use the Mac Connector's `macax` (`tree` action).

## Command-line test modes

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --version
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --transcrever audio.aiff
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --entregar "text" --limpar    # types, checks, then clears
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --mensagens
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --analisar "spoken text"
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
