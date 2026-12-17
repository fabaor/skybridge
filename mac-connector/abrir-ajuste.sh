#!/bin/zsh
set -euo pipefail

# Abre um painel dos Ajustes do Sistema pelo nome amigavel.
# Uso: abrir-ajuste.sh <nome>
#      abrir-ajuste.sh lista

usage() {
  echo "Uso: abrir-ajuste.sh <nome>"
  echo "     abrir-ajuste.sh lista"
  echo "Nomes: wifi, bluetooth, rede, bateria, tela, som, notificacoes,"
  echo "       privacidade, acessibilidade, gravacao-tela, controle-dispositivo,"
  echo "       compartilhamento, geral, atualizacao, armazenamento, usuarios,"
  echo "       teclado, mouse, trackpad, dock, aparencia, login, vpn, icloud, apple-id"
  exit 1
}

normalize() {
  # minusculas e sem acento, para aceitar "Notificações" e "notificacoes"
  printf '%s' "$1" | /usr/bin/tr '[:upper:]' '[:lower:]' | /usr/bin/iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null | /usr/bin/tr -d ' '
}

# id -> URL x-apple.systempreferences (macOS 27, Ajustes do Sistema)
# Cada entrada: chave<TAB>url<TAB>descricao
PANES=$(cat <<'EOF'
wifi	x-apple.systempreferences:com.apple.wifi-settings-extension	Wi-Fi
bluetooth	x-apple.systempreferences:com.apple.BluetoothSettings	Bluetooth
rede	x-apple.systempreferences:com.apple.Network-Settings.extension	Rede
bateria	x-apple.systempreferences:com.apple.Battery-Settings.extension	Bateria
tela	x-apple.systempreferences:com.apple.Displays-Settings.extension	Telas
telas	x-apple.systempreferences:com.apple.Displays-Settings.extension	Telas
som	x-apple.systempreferences:com.apple.Sound-Settings.extension	Som
notificacoes	x-apple.systempreferences:com.apple.Notifications-Settings.extension	Notificacoes
privacidade	x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension	Privacidade e Seguranca
acessibilidade	x-apple.systempreferences:com.apple.Accessibility-Settings.extension	Acessibilidade (zoom, VoiceOver, etc.)
gravacao-tela	x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture	Privacidade: Gravacao de Tela e Audio do Sistema
controle-dispositivo	x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility	Privacidade: Controle do Dispositivo e Acesso a Dados
compartilhamento	x-apple.systempreferences:com.apple.Sharing-Settings.extension	Compartilhamento (em Geral)
geral	x-apple.systempreferences:com.apple.systempreferences.GeneralSettings	Geral
atualizacao	x-apple.systempreferences:com.apple.Software-Update-Settings.extension	Atualizacao de Software (em Geral)
armazenamento	x-apple.systempreferences:com.apple.settings.Storage	Armazenamento (em Geral)
usuarios	x-apple.systempreferences:com.apple.Users-Groups-Settings.extension	Usuarios e Grupos
teclado	x-apple.systempreferences:com.apple.Keyboard-Settings.extension	Teclado
mouse	x-apple.systempreferences:com.apple.Mouse-Settings.extension	Mouse
trackpad	x-apple.systempreferences:com.apple.Trackpad-Settings.extension	Trackpad
dock	x-apple.systempreferences:com.apple.Desktop-Settings.extension	Desktop e Dock
aparencia	x-apple.systempreferences:com.apple.Appearance-Settings.extension	Aparencia
login	x-apple.systempreferences:com.apple.LoginItems-Settings.extension	Itens de Inicio e Extensoes (em Geral)
itens-inicio	x-apple.systempreferences:com.apple.LoginItems-Settings.extension	Itens de Inicio e Extensoes (em Geral)
vpn	x-apple.systempreferences:com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension	VPN
icloud	x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings?icloud	iCloud (Conta Apple)
apple-id	x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings	Conta Apple
EOF
)

if [[ $# -lt 1 ]]; then
  usage
fi

pedido="$1"

if [[ "$(normalize "$pedido")" == "lista" || "$(normalize "$pedido")" == "list" || "$(normalize "$pedido")" == "ajuda" || "$(normalize "$pedido")" == "help" ]]; then
  echo "Paineis disponiveis:"
  printf '%s\n' "$PANES" | /usr/bin/awk -F'\t' '{
    if ($1=="telas" || $1=="itens-inicio") next
    extra=""
    if ($1=="tela") extra=" (ou telas)"
    if ($1=="login") extra=" (ou itens-inicio)"
    if ($1=="mouse") extra=" (so aparece se um mouse estiver conectado)"
    printf "  %-22s  %s%s\n", $1, $3, extra
  }'
  exit 0
fi

chave="$(normalize "$pedido")"
url=""
desc=""
while IFS=$'\t' read -r k u d; do
  [[ -z "$k" ]] && continue
  if [[ "$k" == "$chave" ]]; then
    url="$u"
    desc="$d"
    break
  fi
done <<< "$PANES"

if [[ -z "$url" ]]; then
  echo "Nao reconheci o painel: $pedido" >&2
  echo "Use: abrir-ajuste.sh lista" >&2
  exit 1
fi

/usr/bin/open "$url"
echo "Abri: $chave"
echo "Painel: $desc"
echo "URL: $url"
