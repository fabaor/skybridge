#!/bin/zsh
set -euo pipefail

# Tira um print da tela, reduz para no maximo 1400 px e salva em ~/.skybridge-tmp/print.png
# Uso: print.sh [saida]

TMPDIR="${HOME}/.skybridge-tmp"
RAW="${TMPDIR}/print.png"
OUT="${1:-$RAW}"

mkdir -p "$TMPDIR"

if ! /usr/sbin/screencapture -x "$RAW"; then
  echo "Erro: nao consegui tirar o print. Confira a permissao de Gravacao de Tela e Audio do Sistema para o app que roda este comando (Terminal, seu agente etc.)." >&2
  exit 1
fi

if [[ ! -s "$RAW" ]]; then
  echo "Erro: o print saiu vazio. Confira a permissao de Gravacao de Tela e Audio do Sistema para o app que roda este comando (Terminal, seu agente etc.)." >&2
  exit 1
fi

/usr/bin/sips -Z 1400 "$RAW" >/dev/null

if [[ "$OUT" != "$RAW" ]]; then
  mkdir -p "$(dirname "$OUT")"
  /bin/cp "$RAW" "$OUT"
fi

echo "$OUT"
