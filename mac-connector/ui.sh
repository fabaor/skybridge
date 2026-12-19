#!/bin/zsh
set -euo pipefail

# Le ou usa a janela da frente via System Events.
# Uso:
#   ui.sh janela
#   ui.sh ativar "System Settings"
#   ui.sh clicar "<nome do botao>"
#   ui.sh digitar "<texto>"
#   ui.sh numerar [app]              print da janela com os clicaveis numerados (macax)
#   ui.sh clicar-numero <N>          clica no item N do ultimo print numerado (macax)
#
# Clicar ou digitar algo que mude uma configuracao so deve ser feito
# com o OK do usuario na hora.

usage() {
  echo "Uso: ui.sh janela"
  echo "     ui.sh ativar \"System Settings\""
  echo "     ui.sh clicar \"<nome do botao>\""
  echo "     ui.sh digitar \"<texto>\""
  echo "     ui.sh numerar [app]"
  echo "     ui.sh clicar-numero <N>"
  exit 1
}

if [[ $# -lt 1 ]]; then
  usage
fi

DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="${DIR}/ui.applescript"
cmd="$(printf '%s' "$1" | /usr/bin/tr '[:upper:]' '[:lower:]')"

case "$cmd" in
  janela|window|elementos)
    /usr/bin/osascript "$LIB" janela
    ;;
  ativar|activate|frente)
    if [[ $# -lt 2 ]]; then
      echo "Falta o nome do app." >&2
      usage
    fi
    /usr/bin/osascript "$LIB" ativar "$2"
    ;;
  clicar|click|clique)
    if [[ $# -lt 2 ]]; then
      echo "Falta o nome do botao." >&2
      usage
    fi
    /usr/bin/osascript "$LIB" clicar "$2"
    ;;
  digitar|type|texto)
    if [[ $# -lt 2 ]]; then
      echo "Falta o texto." >&2
      usage
    fi
    /usr/bin/osascript "$LIB" digitar "$2"
    ;;
  numerar|numbered)
    MACAX="$DIR/nativo/macax"
    if [[ ! -x "$MACAX" ]]; then
      echo "Erro: compile o macax antes: cd nativo && swiftc -O -swift-version 5 macax.swift -o macax" >&2
      exit 1
    fi
    if [[ $# -ge 2 ]]; then
      "$MACAX" --pretty "{\"action\":\"numbered_screenshot\",\"app\":\"$2\"}"
    else
      "$MACAX" --pretty '{"action":"numbered_screenshot"}'
    fi
    ;;
  clicar-numero|click-number)
    if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
      echo "Falta o numero (ex.: ui.sh clicar-numero 3)." >&2
      usage
    fi
    MACAX="$DIR/nativo/macax"
    if [[ ! -x "$MACAX" ]]; then
      echo "Erro: compile o macax antes: cd nativo && swiftc -O -swift-version 5 macax.swift -o macax" >&2
      exit 1
    fi
    "$MACAX" --pretty "{\"action\":\"click_number\",\"number\":$2}"
    ;;
  lista|ajuda|help)
    usage
    ;;
  *)
    echo "Comando nao reconhecido: $1" >&2
    usage
    ;;
esac
