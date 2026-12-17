🇺🇸 [English version](README.md)

# Skybridge

*Controle de voz, Chrome e macOS para agentes de IA, em código aberto — uma alternativa aberta ao Skydive para macOS, feita no Brasil.*

O Skybridge deixa um agente de IA no seu Mac **ver e usar o Chrome**, **ler e usar qualquer app do Mac**, e deixa **você falar com ele por um atalho**. São três módulos pequenos, um instalador só e nenhum serviço na nuvem no meio: tudo roda no seu próprio computador.

| Módulo | O que faz |
|---|---|
| **[Conector do Chrome](chrome-connector/README.pt-BR.md)** | Uma extensão do Chrome (Manifest V3) mais uma ponte local em Node.js. O agente lista abas, abre páginas, lê, clica, preenche, digita, tira prints e roda lotes de ações — **só enquanto você deixa a extensão ligada**. |
| **[Conector do Mac + `macax`](mac-connector/README.pt-BR.md)** | Scripts de shell/AppleScript e o `macax`, um ajudante nativo em Swift que lê a árvore de Acessibilidade de qualquer app do Mac em milissegundos: lista janelas e botões, aperta, digita, usa menus, lê texto da tela (OCR) e roda lotes. |
| **[Atalho de voz ⌥G](voice-hotkey/README.pt-BR.md)** | Um app na barra de menus: aperte **⌥G**, fale, aperte **⌥G** de novo, e o que você disse é digitado e enviado para o app que você escolher (por exemplo o chat do seu agente). **Esc** cancela. Por padrão, lê a resposta em voz alta. |

```mermaid
flowchart LR
  You((Você)) -- "⌥G + voz" --> V[Atalho de voz]
  V -- "texto" --> A[App do agente de IA no Mac]
  A -- "HTTP 127.0.0.1 + token" --> B[Ponte do Chrome] --> E[Extensão do Chrome] --> C[(Abas do Chrome)]
  A -- "terminal" --> M[Conector do Mac / macax] --> X[(Qualquer app do macOS)]
```

```
        ⌥G + voz
 você ──────────────► Atalho de voz ──texto──► App do agente de IA
                                                │        │
                          127.0.0.1 + token ────┘        └──── terminal
                                  ▼                              ▼
                     Ponte → extensão → Chrome        macax / scripts → qualquer app
```

## Instalação rápida

Precisa de: macOS, [Node.js](https://nodejs.org/) 18 ou mais novo (Conector do Chrome) e as Xcode Command Line Tools para ter o `swiftc` (`xcode-select --install`).

```bash
git clone https://github.com/fabaor/skybridge.git
cd skybridge
bash install.sh --locale pt-BR     # ou outro código de idioma, ex.: en-US, es-ES
```

O `install.sh`:

- confere se está rodando no macOS e procura o Node.js e o `swiftc`;
- cria um token local aleatório para a ponte do Chrome, se você ainda não tiver um (`~/.chrome-conector/token`, legível só por você);
- instala a ponte do Chrome como LaunchAgent, que inicia no login;
- compila o `macax` e o app de voz no seu Mac (não há binários no repositório) e coloca o **Skybridge Voice.app** em `~/Applications`;
- cria `~/.skybridge/voice.json` com o idioma escolhido;
- mostra os passos manuais que faltam no Chrome e uma lista das permissões do macOS.

Opções: `--no-chrome`, `--no-mac` e `--no-voice` pulam um módulo. Para remover tudo: `bash uninstall.sh` (com `--purge` também apaga o token local e a configuração).

### Terminar no Chrome

1. Abra `chrome://extensions` e ligue o **Modo do desenvolvedor**.
2. Clique em **Carregar sem compactação** e escolha `chrome-connector/extensao`.
3. Rode `cat ~/.chrome-conector/token`, cole o token no popup da extensão, salve e **ligue** a extensão.

## Permissões do macOS

Em **Ajustes do Sistema → Privacidade e Segurança**:

| Permissão | Usada por |
|---|---|
| Microfone | Atalho de voz |
| Reconhecimento de Fala | Atalho de voz |
| Acessibilidade (chamada *Controle do Dispositivo e Acesso a Dados* em versões recentes) | Atalho de voz (colar e enviar), `macax` e `ui.sh` — libere para o app que roda os comandos (seu app de agente ou o Terminal) |
| Gravação de Tela e Áudio do Sistema | `print.sh` e o OCR do `macax` |

## Modelo de segurança

- **Só local.** A ponte do Chrome escuta apenas em `127.0.0.1`. Nada fica exposto à rede nem à internet.
- **Token gerado na sua máquina.** Cada instalação cria o próprio token aleatório. Quem tem o token controla o Chrome enquanto a extensão estiver ligada, então trate como senha e nunca coloque no repositório nem compartilhe. Nenhum token fica guardado neste repositório.
- **O interruptor é seu.** A extensão do Chrome começa desligada; desligada, os comandos não são executados.
- **Sem senhas.** O Skybridge não lê, não guarda e não digita senhas, e não mexe no Chaveiro.
- **Seu agente, suas regras.** Ações que mudam alguma coisa (clicar, digitar, enviar) só devem acontecer com o seu OK. Combine essa regra com o seu agente.

## Uso rápido

Chrome, pelo terminal:

```bash
curl -sS -X POST http://127.0.0.1:8765/cmd \
  -H "X-Token: $(cat ~/.chrome-conector/token)" \
  -H "Content-Type: application/json" \
  -d '{"action":"batch","steps":[{"action":"open_url","url":"https://example.com"},{"action":"read_page"}]}'
```

Apps do Mac, com o `macax`:

```bash
cd mac-connector/nativo
./macax '{"action":"status"}'
./macax --pretty '{"action":"tree","app":"Finder"}'
../print.sh
```

Voz: aperte **⌥G**, diga o pedido, aperte **⌥G** de novo. Troque idioma, atalho e app alvo em `~/.skybridge/voice.json`:

```json
{ "locale": "pt-BR", "hotkey": "option+g", "targetApp": "", "submit": true, "speakReplies": true }
```

## iPhone (opcional)

Veja [docs/iphone-shortcut.md](docs/iphone-shortcut.md) (em inglês) para um guia curto de como iniciar uma conversa por voz com seu assistente pelo iPhone usando Atalhos e Atalhos Vocais.

## Status

- O Conector do Chrome 0.5.0 e o Conector do Mac com `macax` 0.2.1 vêm dos projetos já publicados [chrome-conector](https://github.com/fabaor/chrome-conector) e [mac-conector](https://github.com/fabaor/mac-conector).
- O atalho de voz foi adaptado do app GrokBot Voz, já testado, e generalizado para qualquer idioma e app alvo.

## Autor

**Fabio Rieger** — feito no Brasil.

## Licença

[MIT](LICENSE) © 2026 Fabio Rieger
