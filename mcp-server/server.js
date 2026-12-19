#!/usr/bin/env node
'use strict';

// Servidor MCP nativo do Skybridge — JSON-RPC 2.0 sobre stdio (uma mensagem JSON por linha).
// Zero dependências: só módulos nativos do Node.js (>= 18).
// Expõe o Chrome Conector (ponte HTTP local) e o Mac Conector (macax) como ferramentas MCP.
// Segurança: o token da ponte do Chrome é lido só na hora de cada pedido, nunca é escrito em log
// nem devolvido; o macax é sempre chamado com execFile (sem shell).

const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { execFile } = require('child_process');
const { StringDecoder } = require('string_decoder');

const SERVER_NAME = 'skybridge';
const SERVER_VERSION = '1.0.0';
const SUPPORTED_PROTOCOLS = ['2025-03-26', '2024-11-05'];
const LATEST_PROTOCOL = SUPPORTED_PROTOCOLS[0];

function expandHome(p) {
  return String(p).replace(/^~(?=$|\/)/, os.homedir());
}

const CHROME_URL = process.env.SKYBRIDGE_CHROME_URL || 'http://127.0.0.1:8765/cmd';
const CHROME_TOKEN_FILE = expandHome(process.env.SKYBRIDGE_CHROME_TOKEN_FILE || '~/.chrome-conector/token');
const MACAX_PATH = expandHome(process.env.SKYBRIDGE_MACAX_PATH || '~/mac-conector/nativo/macax');

const CHROME_TIMEOUT_MS = 70_000;
const CHROME_LONG_TIMEOUT_MS = 310_000;
const MACAX_TIMEOUT_MS = 120_000;
const RECIPE_NAME_RE = /^[a-z0-9_-]{1,80}$/;

function logErr(msg) {
  try { process.stderr.write('[skybridge-mcp] ' + redact(String(msg)) + '\n'); } catch { /* ignora */ }
}

// ---------- segredos ----------
let cachedToken = null;
function readChromeToken() {
  let t;
  try {
    t = fs.readFileSync(CHROME_TOKEN_FILE, 'utf8').trim();
  } catch {
    throw new ToolError('não encontrei o token da ponte do Chrome (arquivo de token ausente ou sem permissão). A ponte do Chrome Conector está instalada?');
  }
  if (!t) throw new ToolError('o arquivo de token da ponte do Chrome está vazio');
  cachedToken = t;
  return t;
}
function redact(s) {
  if (cachedToken && cachedToken.length >= 8) s = s.split(cachedToken).join('[token oculto]');
  return s;
}

class ToolError extends Error {}

// ---------- ponte do Chrome ----------
function chromeCmd(body, timeoutMs) {
  return new Promise((resolve) => {
    let token;
    try { token = readChromeToken(); } catch (e) { return resolve({ ok: false, error: e.message }); }
    let url;
    try { url = new URL(CHROME_URL); } catch { return resolve({ ok: false, error: 'SKYBRIDGE_CHROME_URL inválida' }); }
    if (url.protocol !== 'http:') return resolve({ ok: false, error: 'SKYBRIDGE_CHROME_URL precisa ser http:// (ponte local)' });
    const data = Buffer.from(JSON.stringify(body), 'utf8');
    const req = http.request({
      hostname: url.hostname,
      port: url.port || 80,
      path: url.pathname + url.search,
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Content-Length': data.length, 'X-Token': token },
      timeout: timeoutMs,
    }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        let json = null;
        try { json = JSON.parse(text); } catch { /* abaixo */ }
        if (!json || typeof json !== 'object') {
          return resolve({ ok: false, error: 'resposta inválida da ponte do Chrome (HTTP ' + res.statusCode + ')' });
        }
        if (res.statusCode === 401) return resolve({ ok: false, error: 'a ponte do Chrome recusou o token (401)' });
        if (json.ok !== true) {
          return resolve({ ok: false, error: json.error || ('a ponte do Chrome respondeu HTTP ' + res.statusCode), data: json.data });
        }
        resolve({ ok: true, data: json.data });
      });
    });
    req.on('timeout', () => { req.destroy(new Error('timeout')); });
    req.on('error', (err) => {
      const msg = err && err.code === 'ECONNREFUSED'
        ? 'a ponte do Chrome não está rodando em ' + url.host
        : 'falha ao falar com a ponte do Chrome: ' + ((err && err.message) || 'erro');
      resolve({ ok: false, error: msg });
    });
    req.end(data);
  });
}

// ---------- macax ----------
function macax(payload) {
  return new Promise((resolve) => {
    if (!fs.existsSync(MACAX_PATH)) {
      return resolve({ ok: false, error: 'macax não encontrado em ' + MACAX_PATH + ' (ajuste SKYBRIDGE_MACAX_PATH)' });
    }
    execFile(MACAX_PATH, [JSON.stringify(payload)], {
      timeout: MACAX_TIMEOUT_MS,
      maxBuffer: 64 * 1024 * 1024,
      encoding: 'utf8',
    }, (err, stdout, stderr) => {
      let json = null;
      try { json = JSON.parse(String(stdout || '').trim()); } catch { /* abaixo */ }
      if (!json || typeof json !== 'object') {
        const hint = err && err.code === 'ENOENT' ? 'macax não encontrado' : 'o macax não devolveu JSON';
        const detail = String(stderr || '').trim().slice(0, 300);
        return resolve({ ok: false, error: hint + (detail ? ': ' + detail : '') });
      }
      if (json.ok !== true) return resolve({ ok: false, error: json.error || 'o macax falhou', data: json.data });
      resolve({ ok: true, data: json.data, raw: json });
    });
  });
}

// ---------- validação de argumentos ----------
function isPlainObject(v) {
  return v !== null && typeof v === 'object' && !Array.isArray(v);
}
function checkArgs(args, schema) {
  const a = args === undefined ? {} : args;
  if (!isPlainObject(a)) throw new ToolError('arguments precisa ser um objeto');
  const props = schema.properties || {};
  for (const k of Object.keys(a)) {
    if (!Object.prototype.hasOwnProperty.call(props, k)) throw new ToolError('argumento desconhecido: ' + k);
  }
  for (const r of schema.required || []) {
    if (a[r] === undefined || a[r] === null) throw new ToolError('falta o argumento obrigatório: ' + r);
  }
  for (const [k, v] of Object.entries(a)) {
    if (v === undefined || v === null) continue;
    const p = props[k];
    const t = p.type;
    if (t === 'integer' && !(typeof v === 'number' && Number.isInteger(v))) throw new ToolError(k + ' precisa ser um número inteiro');
    if (t === 'number' && typeof v !== 'number') throw new ToolError(k + ' precisa ser um número');
    if (t === 'string' && typeof v !== 'string') throw new ToolError(k + ' precisa ser texto');
    if (t === 'boolean' && typeof v !== 'boolean') throw new ToolError(k + ' precisa ser true ou false');
    if (t === 'array' && !Array.isArray(v)) throw new ToolError(k + ' precisa ser uma lista');
    if (t === 'object' && !isPlainObject(v)) throw new ToolError(k + ' precisa ser um objeto');
    if (p.enum && !p.enum.includes(v)) throw new ToolError(k + ' precisa ser um de: ' + p.enum.join(', '));
    if (p.minimum !== undefined && typeof v === 'number' && v < p.minimum) throw new ToolError(k + ' precisa ser >= ' + p.minimum);
    if (p.pattern && typeof v === 'string' && !new RegExp(p.pattern).test(v)) throw new ToolError(k + ' inválido: use só letras minúsculas, números, - e _');
  }
  return a;
}
function recipeName(name) {
  const s = String(name || '').trim();
  if (!RECIPE_NAME_RE.test(s)) throw new ToolError('nome de receita inválido: use só letras minúsculas, números, - e _');
  return s;
}
function defined(obj) {
  const out = {};
  for (const [k, v] of Object.entries(obj)) if (v !== undefined && v !== null) out[k] = v;
  return out;
}

// ---------- resultados ----------
function textResult(value) {
  const text = typeof value === 'string' ? value : JSON.stringify(value, null, 2);
  return { content: [{ type: 'text', text: redact(text) }] };
}
function errorResult(msg, extra) {
  const body = extra !== undefined ? { error: msg, data: extra } : { error: msg };
  return { content: [{ type: 'text', text: redact(typeof msg === 'string' && extra === undefined ? 'Erro: ' + msg : JSON.stringify(body, null, 2)) }], isError: true };
}
function fromBridge(r) {
  return r.ok ? textResult(r.data === undefined ? { ok: true } : r.data) : errorResult(r.error, r.data);
}

function splitDataUrl(dataUrl) {
  const m = /^data:([^;,]+);base64,(.*)$/s.exec(String(dataUrl || ''));
  return m ? { mime: m[1], b64: m[2] } : null;
}

// ---------- ferramentas ----------
const tabIdProp = { type: 'integer', description: 'ID da aba (vem de chrome_list_tabs).' };
const optTabIdProp = { type: 'integer', description: 'ID da aba (vem de chrome_list_tabs). Sem ele, usa a aba ativa da última janela focada.' };
const recipeNameProp = { type: 'string', pattern: '^[a-z0-9_-]{1,80}$', description: 'Nome da receita: só letras minúsculas, números, - e _ (até 80).' };

const TOOLS = [
  {
    name: 'chrome_list_tabs',
    description: 'Lista as abas abertas no Chrome (tabId, windowId, title, url, active). Só leitura, não mexe em nenhuma aba.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    run: async () => fromBridge(await chromeCmd({ action: 'list_tabs' }, CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_open_tab',
    description: 'Abre uma URL http/https numa nova aba do Chrome e devolve o tabId dela.',
    inputSchema: { type: 'object', properties: { url: { type: 'string', description: 'Endereço http:// ou https://.' } }, required: ['url'], additionalProperties: false },
    run: async (a) => fromBridge(await chromeCmd({ action: 'open_url', url: a.url }, CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_read_page',
    description: 'Lê o conteúdo da aba: URL, título, texto visível e listas de links, botões e campos com seus seletores.',
    inputSchema: { type: 'object', properties: { tabId: tabIdProp }, required: ['tabId'], additionalProperties: false },
    run: async (a) => fromBridge(await chromeCmd({ action: 'read_page', tabId: a.tabId }, CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_numbered_screenshot',
    description: 'Tira um print PNG da aba com os elementos clicáveis numerados e devolve a imagem + a lista estruturada (number, texto, tipo, posição). Use antes de chrome_click_number.',
    inputSchema: { type: 'object', properties: { tabId: tabIdProp }, required: ['tabId'], additionalProperties: false },
    run: async (a) => {
      const r = await chromeCmd({ action: 'numbered_screenshot', tabId: a.tabId }, CHROME_TIMEOUT_MS);
      if (!r.ok) return errorResult(r.error, r.data);
      const d = r.data || {};
      const img = splitDataUrl(d.dataUrl);
      if (!img) return errorResult('a ponte não devolveu a imagem do print numerado');
      const { dataUrl, ...rest } = d;
      return { content: [
        { type: 'image', data: img.b64, mimeType: img.mime || 'image/png' },
        { type: 'text', text: redact(JSON.stringify(rest, null, 2)) },
      ] };
    },
  },
  {
    name: 'chrome_click_number',
    description: 'Clica no elemento com esse número no último print numerado da aba (rode chrome_numbered_screenshot antes).',
    inputSchema: {
      type: 'object',
      properties: {
        tabId: tabIdProp,
        number: { type: 'integer', minimum: 1, description: 'Número do elemento no print numerado.' },
        doubleClick: { type: 'boolean', description: 'Clique duplo.' },
        focus: { type: 'boolean', description: 'Só coloca o foco no elemento, sem clicar.' },
      },
      required: ['tabId', 'number'],
      additionalProperties: false,
    },
    run: async (a) => fromBridge(await chromeCmd(defined({ action: 'click_number', tabId: a.tabId, number: a.number, doubleClick: a.doubleClick, focus: a.focus }), CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_batch',
    description: 'Executa vários passos no Chrome em sequência (até 50). Cada passo é um objeto com "action" (ex.: open_url, read_page, click, fill, type, press_key, wait_for, navigate, screenshot, numbered_screenshot, click_number) e os parâmetros dela. Um passo sem tabId usa a aba do passo anterior.',
    inputSchema: {
      type: 'object',
      properties: {
        actions: { type: 'array', description: 'Lista de passos, cada um {action, ...}.', items: { type: 'object' } },
        tabId: optTabIdProp,
        stopOnError: { type: 'boolean', description: 'Para no primeiro passo que falhar (padrão true).' },
      },
      required: ['actions'],
      additionalProperties: false,
    },
    run: async (a) => {
      if (!a.actions.length) throw new ToolError('actions precisa ter pelo menos um passo');
      for (const s of a.actions) if (!isPlainObject(s) || typeof s.action !== 'string') throw new ToolError('cada passo de actions precisa ser um objeto com "action"');
      return fromBridge(await chromeCmd(defined({ action: 'batch', steps: a.actions, tabId: a.tabId, stopOnError: a.stopOnError }), CHROME_LONG_TIMEOUT_MS));
    },
  },
  {
    name: 'chrome_record_start',
    description: 'Começa a gravar uma receita ("ensinar fazendo"): aparece a pílula "Gravando" na página e os cliques/textos do usuário viram passos.',
    inputSchema: { type: 'object', properties: { name: recipeNameProp, tabId: optTabIdProp }, required: ['name'], additionalProperties: false },
    run: async (a) => fromBridge(await chromeCmd(defined({ action: 'record_start', name: recipeName(a.name), tabId: a.tabId }), CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_record_stop',
    description: 'Para a gravação em andamento e salva a receita em ~/.chrome-conector/receitas/.',
    inputSchema: { type: 'object', properties: { tabId: optTabIdProp }, additionalProperties: false },
    run: async (a) => fromBridge(await chromeCmd(defined({ action: 'record_stop', tabId: a.tabId }), CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_recipe_list',
    description: 'Lista as receitas salvas (nome, quantidade de passos, URL inicial, data).',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    run: async () => fromBridge(await chromeCmd({ action: 'recipe_list' }, CHROME_TIMEOUT_MS)),
  },
  {
    name: 'chrome_recipe_run',
    description: 'Repete uma receita salva. Campos gravados como {{senha}} ou {{variavel}} recebem o valor em vars.',
    inputSchema: {
      type: 'object',
      properties: {
        name: recipeNameProp,
        tabId: optTabIdProp,
        navigate: { type: 'boolean', description: 'Antes, abre a URL inicial da receita na aba.' },
        vars: { type: 'object', description: 'Valores para as variáveis da receita, ex.: {"senha": "..."}.' },
        stepDelayMs: { type: 'integer', minimum: 0, description: 'Pausa entre passos em ms (padrão 300, máx. 10000).' },
      },
      required: ['name'],
      additionalProperties: false,
    },
    run: async (a) => fromBridge(await chromeCmd(defined({ action: 'recipe_run', name: recipeName(a.name), tabId: a.tabId, navigate: a.navigate, vars: a.vars, stepDelayMs: a.stepDelayMs }), CHROME_LONG_TIMEOUT_MS)),
  },
  {
    name: 'chrome_recipe_delete',
    description: 'Apaga uma receita salva.',
    inputSchema: { type: 'object', properties: { name: recipeNameProp }, required: ['name'], additionalProperties: false },
    run: async (a) => fromBridge(await chromeCmd({ action: 'recipe_delete', name: recipeName(a.name) }, CHROME_TIMEOUT_MS)),
  },
  {
    name: 'mac_tree',
    description: 'Lê a árvore de acessibilidade de um app do Mac (ou do app da frente): elementos com papel, título, valor e caminho.',
    inputSchema: {
      type: 'object',
      properties: {
        app: { type: 'string', description: 'Nome do app, ex.: "Finder". Sem ele, o app da frente.' },
        max_depth: { type: 'integer', minimum: 0, description: 'Profundidade máxima da árvore (padrão 6).' },
      },
      additionalProperties: false,
    },
    run: async (a) => fromBridge(await macax(defined({ action: 'tree', app: a.app, depth: a.max_depth }))),
  },
  {
    name: 'mac_numbered_screenshot',
    description: 'Tira um print PNG da janela de um app do Mac (ou da tela toda) com os elementos clicáveis numerados e devolve a imagem + a lista (number, role, text, posição). Use antes de mac_click_number.',
    inputSchema: {
      type: 'object',
      properties: {
        app: { type: 'string', description: 'Nome do app, ex.: "Finder". Sem ele, o app da frente.' },
        screen: { type: 'boolean', description: 'true = tela inteira em vez da janela do app.' },
        limit: { type: 'integer', minimum: 1, description: 'Máximo de elementos marcados (padrão 150).' },
      },
      additionalProperties: false,
    },
    run: async (a) => {
      const r = await macax(defined({ action: 'numbered_screenshot', app: a.app, screen: a.screen, limit: a.limit }));
      if (!r.ok) return errorResult(r.error, r.data);
      const d = r.data || {};
      if (!d.image || !fs.existsSync(d.image)) return errorResult('o macax não gerou a imagem do print numerado');
      let b64;
      try { b64 = fs.readFileSync(d.image).toString('base64'); } catch { return errorResult('não consegui ler a imagem ' + d.image); }
      const { items, ...rest } = d;
      return { content: [
        { type: 'image', data: b64, mimeType: 'image/png' },
        { type: 'text', text: redact(JSON.stringify({ ...rest, items }, null, 2)) },
      ] };
    },
  },
  {
    name: 'mac_click_number',
    description: 'Clica no elemento com esse número no último print numerado do Mac (rode mac_numbered_screenshot antes). Com dry: true só informa onde clicaria.',
    inputSchema: {
      type: 'object',
      properties: {
        number: { type: 'integer', minimum: 1, description: 'Número do elemento no print numerado.' },
        doubleClick: { type: 'boolean', description: 'Clique duplo.' },
        clicks: { type: 'integer', minimum: 1, description: 'Quantidade de cliques.' },
        button: { type: 'string', enum: ['left', 'right'], description: 'Botão do mouse (padrão left).' },
        dry: { type: 'boolean', description: 'true = só simula e devolve a posição, sem clicar.' },
      },
      required: ['number'],
      additionalProperties: false,
    },
    run: async (a) => fromBridge(await macax(defined({ action: 'click_number', number: a.number, doubleClick: a.doubleClick, clicks: a.clicks, button: a.button, dry: a.dry }))),
  },
  {
    name: 'mac_action',
    description: 'Manda um comando JSON direto ao macax. payload precisa ter "action": status, apps, open_app, windows, tree, find, press, focus, type, key, menu, wait_for, ocr, click_at, enable_ax, numbered_screenshot, click_number, sleep ou batch (com "steps"). Ex.: {"action":"open_app","app":"Calculator"}.',
    inputSchema: {
      type: 'object',
      properties: { payload: { type: 'object', description: 'Comando do macax, objeto com "action" (texto).', required: ['action'] } },
      required: ['payload'],
      additionalProperties: false,
    },
    run: async (a) => {
      if (typeof a.payload.action !== 'string' || !a.payload.action) throw new ToolError('payload.action precisa ser um texto');
      const r = await macax(a.payload);
      return r.ok ? textResult(r.raw) : errorResult(r.error, r.data);
    },
  },
];
const TOOL_MAP = new Map(TOOLS.map((t) => [t.name, t]));

// ---------- JSON-RPC ----------
function send(msg) {
  process.stdout.write(JSON.stringify(msg) + '\n');
}
function reply(id, result) { send({ jsonrpc: '2.0', id, result }); }
function replyError(id, code, message, data) {
  const error = { code, message: redact(message) };
  if (data !== undefined) error.data = data;
  send({ jsonrpc: '2.0', id: id === undefined ? null : id, error });
}

async function handleMessage(msg) {
  if (!isPlainObject(msg) || msg.jsonrpc !== '2.0' || typeof msg.method !== 'string') {
    const id = isPlainObject(msg) && (typeof msg.id === 'string' || typeof msg.id === 'number') ? msg.id : null;
    return replyError(id, -32600, 'Invalid Request');
  }
  const isNotification = msg.id === undefined;
  const { id, method, params } = msg;
  if (isNotification) return; // notifications/initialized, notifications/cancelled etc.: sem resposta

  switch (method) {
    case 'initialize': {
      const asked = params && typeof params.protocolVersion === 'string' ? params.protocolVersion : null;
      const protocolVersion = asked && SUPPORTED_PROTOCOLS.includes(asked) ? asked : LATEST_PROTOCOL;
      return reply(id, {
        protocolVersion,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
        instructions: 'Ferramentas do Skybridge: controle do Chrome (abas, leitura, cliques numerados, lotes, receitas gravadas) e do Mac (árvore de acessibilidade, print numerado, cliques).',
      });
    }
    case 'ping':
      return reply(id, {});
    case 'tools/list':
      return reply(id, { tools: TOOLS.map(({ name, description, inputSchema }) => ({ name, description, inputSchema })) });
    case 'tools/call': {
      if (!isPlainObject(params) || typeof params.name !== 'string') return replyError(id, -32602, 'Invalid params: falta params.name');
      const tool = TOOL_MAP.get(params.name);
      if (!tool) return replyError(id, -32602, 'Unknown tool: ' + params.name);
      let args;
      try {
        args = checkArgs(params.arguments, tool.inputSchema);
      } catch (e) {
        return reply(id, errorResult(e.message));
      }
      try {
        return reply(id, await tool.run(args));
      } catch (e) {
        if (e instanceof ToolError) return reply(id, errorResult(e.message));
        logErr('erro em ' + tool.name + ': ' + ((e && e.message) || e));
        return reply(id, errorResult('erro interno ao executar ' + tool.name));
      }
    }
    default:
      return replyError(id, -32601, 'Method not found: ' + method);
  }
}

// Fila: processa as mensagens em ordem, uma de cada vez (a ponte do Chrome só aceita um comando por vez).
let queue = Promise.resolve();
let pending = 0;
let stdinEnded = false;
function enqueue(line) {
  const trimmed = line.trim();
  if (!trimmed) return;
  pending += 1;
  queue = queue.then(async () => {
    let msg;
    try { msg = JSON.parse(trimmed); } catch { replyError(null, -32700, 'Parse error'); return; }
    if (Array.isArray(msg)) { replyError(null, -32600, 'Invalid Request: lotes JSON-RPC não são aceitos'); return; }
    try { await handleMessage(msg); } catch (e) { logErr('erro ao tratar mensagem: ' + ((e && e.message) || e)); }
  }).finally(() => {
    pending -= 1;
    if (stdinEnded && pending === 0) process.exit(0);
  });
}

const decoder = new StringDecoder('utf8');
let buffer = '';
process.stdin.on('data', (chunk) => {
  buffer += decoder.write(chunk);
  let nl;
  while ((nl = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, nl).replace(/\r$/, '');
    buffer = buffer.slice(nl + 1);
    enqueue(line);
  }
});
process.stdin.on('end', () => {
  buffer += decoder.end();
  if (buffer.trim()) enqueue(buffer);
  buffer = '';
  stdinEnded = true;
  if (pending === 0) process.exit(0);
});
process.stdin.on('error', (e) => logErr('erro no stdin: ' + ((e && e.message) || e)));
process.stdout.on('error', () => process.exit(0));
