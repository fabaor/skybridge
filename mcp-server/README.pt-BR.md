# Skybridge MCP — servidor MCP nativo

Expõe o **Chrome Conector** e o **Mac Conector** (`macax`) do Skybridge como ferramentas [MCP](https://modelcontextprotocol.io), para qualquer cliente MCP: Claude Desktop, Claude Code, Cursor e outros.

- **Zero dependências**: só Node.js (>= 18). Não precisa de `npm install`.
- JSON-RPC 2.0 sobre stdio (uma mensagem JSON por linha), protocolos MCP `2024-11-05` e `2025-03-26`.
- O token da ponte do Chrome é lido de `~/.chrome-conector/token` só na hora de cada pedido e nunca aparece em respostas ou logs. O `macax` é chamado com `execFile` (sem shell).

Autor: Fabio Rieger.

## Instalação

Copie esta pasta para `~/skybridge-mcp/` e dê permissão de execução:

    chmod +x ~/skybridge-mcp/server.js

Pré-requisitos: a ponte do Chrome Conector rodando (porta 8765) com a extensão ligada, e o `macax` compilado em `~/mac-conector/nativo/macax`.

## Configuração (variáveis de ambiente, todas opcionais)

| Variável | Padrão |
| --- | --- |
| `SKYBRIDGE_CHROME_URL` | `http://127.0.0.1:8765/cmd` |
| `SKYBRIDGE_CHROME_TOKEN_FILE` | `~/.chrome-conector/token` |
| `SKYBRIDGE_MACAX_PATH` | `~/mac-conector/nativo/macax` |

## Plugar em 1 passo

Troque `/Users/macbook` pelo seu usuário se for diferente.

**Claude Code** (terminal):

    claude mcp add skybridge -- node /Users/macbook/skybridge-mcp/server.js

**Cursor** — em `~/.cursor/mcp.json`:

    {"mcpServers":{"skybridge":{"command":"node","args":["/Users/macbook/skybridge-mcp/server.js"]}}}

**Claude Desktop** — em `~/Library/Application Support/Claude/claude_desktop_config.json`:

    {"mcpServers":{"skybridge":{"command":"node","args":["/Users/macbook/skybridge-mcp/server.js"]}}}

Se o cliente não achar o `node`, use o caminho completo (descubra com `which node`, por exemplo `/usr/local/bin/node`). Depois reinicie o cliente.

## Ferramentas

### Chrome
| Ferramenta | Argumentos |
| --- | --- |
| `chrome_list_tabs` | — |
| `chrome_open_tab` | `url` |
| `chrome_read_page` | `tabId` |
| `chrome_numbered_screenshot` | `tabId` → imagem PNG + lista de elementos numerados |
| `chrome_click_number` | `tabId`, `number`, `doubleClick`?, `focus`? |
| `chrome_batch` | `actions` (lista de passos `{action, ...}`), `tabId`?, `stopOnError`? |
| `chrome_record_start` | `name`, `tabId`? |
| `chrome_record_stop` | `tabId`? |
| `chrome_recipe_list` | — |
| `chrome_recipe_run` | `name`, `tabId`?, `navigate`?, `vars`?, `stepDelayMs`? |
| `chrome_recipe_delete` | `name` |

### Mac
| Ferramenta | Argumentos |
| --- | --- |
| `mac_tree` | `app`?, `max_depth`? |
| `mac_numbered_screenshot` | `app`?, `screen`?, `limit`? → imagem PNG + lista de elementos numerados |
| `mac_click_number` | `number`, `doubleClick`?, `clicks`?, `button`?, `dry`? |
| `mac_action` | `payload` (objeto com `action`: `open_app`, `click_at`, `type`, `key`, `menu`, `find`, `press`, `ocr`, `batch`...) |

Os cliques numerados precisam de um print numerado feito antes (na mesma aba, no Chrome). `dry: true` no Mac só mostra onde clicaria.

## Erros

Falhas das ferramentas (ponte parada, aba inexistente, argumento inválido) voltam como resultado com `isError: true` e a mensagem. Ferramenta desconhecida volta como erro JSON-RPC `-32602`.
