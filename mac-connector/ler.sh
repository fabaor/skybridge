#!/bin/zsh
set -euo pipefail

# Le informacoes do Mac, sem mudar nada.
# Uso: ler.sh <tema>
# Temas: wifi, bateria, armazenamento, versao, tela, compartilhamento, tailscale, tudo

usage() {
  echo "Uso: ler.sh <tema>"
  echo "Temas: wifi, bateria, armazenamento, versao, tela, compartilhamento, tailscale, tudo"
  exit 1
}

normalize() {
  printf '%s' "$1" | /usr/bin/tr '[:upper:]' '[:lower:]' | /usr/bin/iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null | /usr/bin/tr -d ' '
}

tema_wifi() {
  echo "== Wi-Fi =="
  # Descobre a interface Wi-Fi (em geral en0)
  local iface
  iface="$(/usr/sbin/networksetup -listallhardwareports 2>/dev/null | /usr/bin/awk '
    /^Hardware Port: (Wi-Fi|AirPort)$/ {wifi=1; next}
    wifi && /^Device:/ {print $2; exit}
  ')"
  if [[ -z "${iface:-}" ]]; then
    iface="en0"
  fi
  echo "Interface: $iface"

  local ssid=""
  # ipconfig getsummary costuma trazer o SSID no macOS atual
  ssid="$(/usr/sbin/ipconfig getsummary "$iface" 2>/dev/null | /usr/bin/awk -F' : ' '
    /[[:space:]]SSID :/ && $2 !~ /<redacted>/ {gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}
  ')"
  if [[ -z "$ssid" ]]; then
    local airport
    airport="$(/usr/sbin/networksetup -getairportnetwork "$iface" 2>/dev/null || true)"
    if [[ "$airport" == *"You are not associated"* ]]; then
      ssid=""
    elif [[ -n "$airport" ]]; then
      ssid="$(printf '%s' "$airport" | /usr/bin/sed 's/^Current Wi-Fi Network: //')"
    fi
  fi
  local ip
  ip="$(/usr/sbin/ipconfig getifaddr "$iface" 2>/dev/null || true)"

  if [[ -n "$ssid" && "$ssid" != *"not associated"* && "$ssid" != *"<redacted>"* ]]; then
    echo "Rede: $ssid"
  elif [[ -n "${ip:-}" ]]; then
    echo "Rede: conectado (o macOS ocultou o nome da rede)"
  else
    echo "Rede: nao conectado, ou o nome nao ficou visivel"
  fi
  if [[ -n "${ip:-}" ]]; then
    echo "IP local: $ip"
  fi
}

tema_bateria() {
  echo "== Bateria =="
  /usr/bin/pmset -g batt 2>/dev/null || echo "Nao consegui ler a bateria."
}

tema_armazenamento() {
  echo "== Armazenamento =="
  /bin/df -h / /System/Volumes/Data 2>/dev/null | /usr/bin/awk 'NR==1 || $0 ~ /^\/|Data/'
}

tema_versao() {
  echo "== macOS =="
  /usr/bin/sw_vers
  echo "Arquitetura: $(/usr/bin/uname -m)"
  echo "Host: $(/usr/sbin/scutil --get ComputerName 2>/dev/null || /usr/bin/uname -n)"
}

tema_tela() {
  echo "== Telas =="
  # Evita serial e demais dados de identificacao; fica so com nome, resolucao e refresh
  /usr/sbin/system_profiler SPDisplaysDataType 2>/dev/null | /usr/bin/awk '
    /Display Type:/ || /Resolution:/ || /UI Looks like:/ || /Main Display:/ || /Mirror:/ || /Online:/ || /Refresh Rate:/ || /Connection Type:/ {print}
    /^[[:space:]]+[A-Za-z0-9].*:$/ {
      name=$0
      if (name !~ /Chipset|Displays|Graphics|VRAM|Metal|Vendor|Device ID|ROM|Revision|Bus|Firmware|Serial|Display Serial|Television|GuID|Markets/) {
        print name
      }
    }
  '
}

tema_compartilhamento() {
  echo "== Compartilhamento =="
  if /usr/bin/command -v sharing >/dev/null 2>&1; then
    /usr/sbin/sharing -l 2>/dev/null || /usr/bin/sharing -l 2>/dev/null || echo "(comando sharing indisponivel)"
  else
    echo "(comando sharing nao encontrado)"
  fi

  # Complemento so de leitura: servicos conhecidos, sem ligar nem desligar nada
  _svc() {
    local label="$1"
    local name="$2"
    if /bin/launchctl print "system/$name" >/dev/null 2>&1; then
      local state
      state="$(/bin/launchctl print "system/$name" 2>/dev/null | /usr/bin/awk '/state = / {print $3; exit}')"
      echo "$label: servico encontrado (${state:-estado indefinido})"
    else
      echo "$label: nao deu para confirmar"
    fi
  }
  echo "-- servicos --"
  _disabled() {
    local label="$1"
    local name="$2"
    local line
    line="$(/bin/launchctl print-disabled system 2>/dev/null | /usr/bin/awk -v n="$name" 'index($0, n){print; exit}')"
    if [[ "$line" == *"=> enabled"* ]]; then
      echo "$label: ligado"
    elif [[ "$line" == *"=> disabled"* ]]; then
      echo "$label: desligado"
    else
      _svc "$label" "$name"
    fi
  }
  _disabled "Compartilhamento de Tela" "com.apple.screensharing"
  _disabled "Gerenciamento Remoto" "com.apple.RemoteDesktop.agent"
  _disabled "Login Remoto (SSH)" "com.openssh.sshd"
  _disabled "Compartilhamento de Arquivos" "com.apple.smbd"
}

tema_tailscale() {
  echo "== Tailscale =="
  local ts=""
  if /usr/bin/command -v tailscale >/dev/null 2>&1; then
    ts="$(/usr/bin/command -v tailscale)"
  elif [[ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ]]; then
    ts="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
  elif [[ -x /usr/local/bin/tailscale ]]; then
    ts="/usr/local/bin/tailscale"
  fi
  if [[ -z "$ts" ]]; then
    echo "CLI do Tailscale nao encontrada."
    return 0
  fi
  echo "CLI: $ts"
  # So o status da rede. Nunca imprime chaves, tokens ou arquivos de auth.
  "$ts" status --peers=true 2>/dev/null || "$ts" status 2>/dev/null || echo "Nao consegui ler o status."
}

if [[ $# -lt 1 ]]; then
  usage
fi

chave="$(normalize "$1")"

case "$chave" in
  lista|list|ajuda|help)
    echo "Temas: wifi, bateria, armazenamento, versao, tela, compartilhamento, tailscale, tudo"
    ;;
  wifi|wi-fi|rede-wifi)
    tema_wifi
    ;;
  bateria|battery)
    tema_bateria
    ;;
  armazenamento|disco|storage)
    tema_armazenamento
    ;;
  versao|macos|sistema)
    tema_versao
    ;;
  tela|telas|display|monitor)
    tema_tela
    ;;
  compartilhamento|sharing)
    tema_compartilhamento
    ;;
  tailscale|tail)
    tema_tailscale
    ;;
  tudo|all)
    tema_versao; echo
    tema_wifi; echo
    tema_bateria; echo
    tema_tela; echo
    tema_armazenamento; echo
    tema_compartilhamento; echo
    tema_tailscale
    ;;
  *)
    echo "Nao reconheci o tema: $1" >&2
    usage
    ;;
esac
