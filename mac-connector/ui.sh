#!/bin/zsh
set -euo pipefail

# Le ou usa a janela da frente via System Events.
# Uso:
#   ui.sh janela
#   ui.sh ativar "System Settings"
#   ui.sh clicar "<nome do botao>"
#   ui.sh digitar "<texto>"
#
# Clicar ou digitar algo que mude uma configuracao so deve ser feito
# com o OK do usuario na hora.

usage() {
  echo "Uso: ui.sh janela"
  echo "     ui.sh ativar \"System Settings\""
  echo "     ui.sh clicar \"<nome do botao>\""
  echo "     ui.sh digitar \"<texto>\""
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
  lista|ajuda|help)
    usage
    ;;
  *)
    echo "Comando nao reconhecido: $1" >&2
    usage
    ;;
esac
