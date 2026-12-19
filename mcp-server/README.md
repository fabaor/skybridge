# Skybridge MCP — native MCP server

Exposes Skybridge's **Chrome Connector** and **Mac Connector** (`macax`) as [MCP](https://modelcontextprotocol.io) tools for any MCP client: Claude Desktop, Claude Code, Cursor and others.

- **Zero dependencies**: Node.js (>= 18) only. No `npm install` needed.
- JSON-RPC 2.0 over stdio (newline-delimited JSON), MCP protocols `2024-11-05` and `2025-03-26`.
- The Chrome bridge token is read from `~/.chrome-conector/token` only when a request is made and never shows up in responses or logs. `macax` is called with `execFile` (no shell).

Author: Fabio Rieger.

## Install

Copy this folder to `~/skybridge-mcp/` and make it executable:

    chmod +x ~/skybridge-mcp/server.js

Requires the Chrome Connector bridge running (port 8765) with the extension enabled, and `macax` built at `~/mac-conector/nativo/macax`.

## Configuration (optional environment variables)

| Variable | Default |
| --- | --- |
| `SKYBRIDGE_CHROME_URL` | `http://127.0.0.1:8765/cmd` |
| `SKYBRIDGE_CHROME_TOKEN_FILE` | `~/.chrome-conector/token` |
| `SKYBRIDGE_MACAX_PATH` | `~/mac-conector/nativo/macax` |

## Plug in

Replace `/Users/macbook` with your home folder if different.

**Claude Code** (terminal):

    claude mcp add skybridge -- node /Users/macbook/skybridge-mcp/server.js

**Cursor** — in `~/.cursor/mcp.json`:

    {"mcpServers":{"skybridge":{"command":"node","args":["/Users/macbook/skybridge-mcp/server.js"]}}}

**Claude Desktop** — in `~/Library/Application Support/Claude/claude_desktop_config.json`:

    {"mcpServers":{"skybridge":{"command":"node","args":["/Users/macbook/skybridge-mcp/server.js"]}}}

If the client cannot find `node`, use its full path (`which node`, e.g. `/usr/local/bin/node`). Then restart the client.

## Tools

### Chrome
| Tool | Arguments |
| --- | --- |
| `chrome_list_tabs` | — |
| `chrome_open_tab` | `url` |
| `chrome_read_page` | `tabId` |
| `chrome_numbered_screenshot` | `tabId` → PNG image + numbered element list |
| `chrome_click_number` | `tabId`, `number`, `doubleClick`?, `focus`? |
| `chrome_batch` | `actions` (list of steps `{action, ...}`), `tabId`?, `stopOnError`? |
| `chrome_record_start` | `name`, `tabId`? |
| `chrome_record_stop` | `tabId`? |
| `chrome_recipe_list` | — |
| `chrome_recipe_run` | `name`, `tabId`?, `navigate`?, `vars`?, `stepDelayMs`? |
| `chrome_recipe_delete` | `name` |

### Mac
| Tool | Arguments |
| --- | --- |
| `mac_tree` | `app`?, `max_depth`? |
| `mac_numbered_screenshot` | `app`?, `screen`?, `limit`? → PNG image + numbered element list |
| `mac_click_number` | `number`, `doubleClick`?, `clicks`?, `button`?, `dry`? |
| `mac_action` | `payload` (object with `action`: `open_app`, `click_at`, `type`, `key`, `menu`, `find`, `press`, `ocr`, `batch`...) |

Numbered clicks need a numbered screenshot taken first (in the same tab, on Chrome). `dry: true` on the Mac only reports where it would click.

## Errors

Tool failures (bridge down, missing tab, invalid argument) come back as a result with `isError: true` and the message. An unknown tool comes back as JSON-RPC error `-32602`.
