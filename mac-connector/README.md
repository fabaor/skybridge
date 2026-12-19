🇧🇷 [Versão em Português](README.pt-BR.md)

# Skybridge · Mac Connector

Part of [Skybridge](../README.md). Originally published as [mac-conector](https://github.com/fabaor/mac-conector).

Lightweight shell (zsh) and AppleScript scripts that an AI agent (for example Grok Bot) uses through its access to the Mac terminal. With them, the agent can:

- **take a screenshot** (`print.sh`);
- **read information about the Mac** without changing anything: Wi-Fi, battery, storage, version, displays, sharing and Tailscale (`ler.sh`);
- **open System Settings panels** by name (`abrir-ajuste.sh`);
- **read the front window** (app, title, buttons and fields) and, with your OK, bring an app to the front, click or type using macOS Accessibility (`ui.sh`);
- **read and use any Mac app in milliseconds** through macOS Accessibility, with the native Swift helper `macax` (`nativo/`).

It installs nothing and doesn't use Homebrew or npm: only tools that already come with macOS.

## What you need

- macOS (the Settings panels were mapped on macOS 27; on earlier versions a panel may open somewhere else).
- An AI agent app (or you, in Terminal) that can run commands on the Mac.

## macOS permissions

In **System Settings → Privacy & Security**:

1. **Screen & System Audio Recording** → turn on the app that runs the commands (your agent app or Terminal). Required for `print.sh`.
2. **Device Control and Data Access** → turn on the app that runs the commands (your agent app or Terminal). This is the permission formerly called Accessibility, required to read buttons, click and type (`ui.sh` and `macax`). If that app doesn't appear in the list, use the **+** button to add it.

Shortcuts to open these panels:

```
./abrir-ajuste.sh gravacao-tela
./abrir-ajuste.sh controle-dispositivo
```

After granting a permission, you may need to quit and reopen the app that runs the commands.

## How to install

```
git clone https://github.com/fabaor/skybridge.git
cd skybridge/mac-connector
chmod +x *.sh
```

You can put the folder anywhere. The scripts find their helper files (`ui.applescript`) relative to their own folder, so they work from any directory.

## Usage

### `print.sh`

Takes a screenshot (silently), scales it down to at most 1400 px and saves it to `~/.skybridge-tmp/print.png`.

```
./print.sh
./print.sh ~/Desktop/print.png
```

### `ler.sh`

Only reads information, without changing anything.

```
./ler.sh lista
./ler.sh wifi
./ler.sh bateria
./ler.sh tudo
```

Topics: `wifi`, `bateria`, `armazenamento`, `versao`, `tela`, `compartilhamento`, `tailscale`, `tudo`.

The Wi-Fi network name may be hidden by macOS, even when connected. The `tailscale` topic shows the status of your Tailscale network (device names and addresses), so don't share that output publicly.

### `abrir-ajuste.sh`

Opens a System Settings panel by name.

```
./abrir-ajuste.sh lista
./abrir-ajuste.sh wifi
./abrir-ajuste.sh gravacao-tela
./abrir-ajuste.sh controle-dispositivo
```

Names: `wifi`, `bluetooth`, `rede`, `bateria`, `tela` (or `telas`), `som`, `notificacoes`, `privacidade`, `acessibilidade`, `gravacao-tela`, `controle-dispositivo`, `compartilhamento`, `geral`, `atualizacao`, `armazenamento`, `usuarios`, `teclado`, `mouse`, `trackpad`, `dock`, `aparencia`, `login` (or `itens-inicio`), `vpn`, `icloud`, `apple-id`.

Watch out for the three that are easy to mix up:

- `acessibilidade` opens the **Accessibility** panel (VoiceOver, zoom, etc.).
- `controle-dispositivo` opens **Device Control and Data Access**, under Privacy & Security.
- `gravacao-tela` opens **Screen & System Audio Recording**, in the same place.

The `mouse` panel only appears in Settings when a mouse is connected.

### `ui.sh`

Reads or uses the window that is in front.

```
./ui.sh janela
./ui.sh ativar "System Settings"
./ui.sh clicar "Geral"
./ui.sh digitar "texto"
```

`janela` lists the front app, the window title and the visible buttons and elements (the list is cut off at 200 items; password fields appear without their value). In System Settings, the sidebar items almost never expose their name; the script translates the identifier, so `Geral`, `Wi-Fi`, `Privacidade e Seguranca` etc. show up and can be clicked.

`ativar` brings an app to the front. Use it before clicking, so you don't hit another window.

`ui.sh numerar` takes a screenshot of the front window with the clickable elements numbered, and `ui.sh clicar-numero <N>` clicks item `N`. Both use `macax` (it must be compiled); with an app name, `ui.sh numerar "Finder"` uses that app's window.

### `macax` (new, in Swift)

`macax` is a native helper, written in Swift and using only Apple frameworks, that reads and uses any Mac app through the Accessibility (AX) tree. It does the same kind of thing as `ui.sh`, but much faster: `ui.sh` uses osascript/System Events and takes seconds (sometimes tens of seconds) to read a window, while `macax` answers in milliseconds and needs no background process.

The source is in [`nativo/macax.swift`](nativo/macax.swift). The compiled binary is not in the repository: you build it on your Mac.

**Build.** You need `swiftc`, which comes with the Xcode Command Line Tools (`xcode-select --install` if they aren't installed yet):

```
cd nativo
swiftc -O -swift-version 5 macax.swift -o macax
```

**Permissions.** The same as `ui.sh`: **Device Control and Data Access** (formerly Accessibility) to read and use apps, and **Screen & System Audio Recording** only for the `ocr` action. The `status` action shows whether both are granted to whoever runs the command.

**Format.** Each command is a JSON object, passed as an argument or through stdin. The answer is JSON too: `{"action","ok","ms","data"}` or `{"action","ok":false,"ms","error"}`. Use `--pretty` for easier reading.

```
cd nativo
./macax '{"action":"status"}'
./macax '{"action":"apps"}'
./macax --pretty '{"action":"windows","app":"Finder"}'
```

**Actions:**

| action | what it does |
|---|---|
| `status` | shows permissions and version |
| `apps` | lists open apps |
| `open_app` | opens an app and waits for its window |
| `windows` | lists windows |
| `tree` | shows the window's Accessibility tree |
| `find` | finds elements by `role` and/or `title` text |
| `press` | presses a button or item (`dry:true` only shows what it would press) |
| `focus` | focuses an element or brings the app and window to the front |
| `type` | types text |
| `key` | presses a shortcut, such as `cmd+n`, `return` or `tab` |
| `menu` | lists the menu bar; with `press:true` it runs the item |
| `wait_for` | waits for an element to appear (or disappear) |
| `enable_ax` | turns on full Accessibility in Electron apps (already automatic) |
| `ocr` | reads on-screen text with Apple's Vision |
| `click_at` | clicks a screen point (fallback for apps without Accessibility) |
| `numbered_screenshot` | screenshot of the window with the clickable elements numbered; saves the image and the number map |
| `click_number` | clicks item `number` from the latest numbered screenshot |
| `sleep` | waits a few milliseconds |

**Batch.** Several steps in a single call. Top-level fields, such as `app`, are defaults for every step, and the batch stops at the first error (`stopOnError` is `true` by default):

```
./macax '{"action":"batch","app":"Ajustes","steps":[
  {"action":"open_app"},
  {"action":"press","role":"AXButton","title":"Geral","exact":true},
  {"action":"wait_for","role":"AXButton","title":"Sobre"},
  {"action":"find","role":"AXStaticText","limit":100}
]}'
```

The exit code is 0 if everything succeeded, 1 if something failed and 2 if the JSON is invalid.

Actions that change something (`press`, `type`, `key`, `click_at`, `menu` with `press:true`) follow the same rule as `ui.sh`: only with your explicit OK at that moment.

Details of each action, how to target an element, examples and known limits are in [`nativo/README.pt-BR.md`](nativo/README.pt-BR.md) (in Portuguese).

## Security

- **Never put passwords, tokens or keys in project files**, screenshots or chats. Tokens and passwords must never go into project files.
- Reading the screen, opening a Settings panel and listing buttons is harmless. **Clicking, typing, changing settings or using `sudo` should only happen with your explicit OK at that moment.** Agree on this rule with your agent.
- Screenshots and `ler.sh` output may show personal data (names, emails, networks, addresses). Review them before sharing.
- Use at your own risk. This software is provided as is, without warranty; see the [MIT license](../LICENSE).

## License

[MIT](../LICENSE)
