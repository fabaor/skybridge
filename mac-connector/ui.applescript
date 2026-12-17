using terms from application "System Events"
on run argv
	if (count of argv) is 0 then return "Uso: ui.applescript janela | ativar app | clicar nome | digitar texto"
	set cmd to item 1 of argv
	if cmd is "janela" then return janela()
	if cmd is "ativar" then
		if (count of argv) < 2 then return "Falta o nome do app."
		return ativar(item 2 of argv)
	end if
	if cmd is "clicar" then
		if (count of argv) < 2 then return "Falta o nome do botao."
		return clicar(item 2 of argv)
	end if
	if cmd is "digitar" then
		if (count of argv) < 2 then return "Falta o texto."
		return digitar(item 2 of argv)
	end if
	return "Comando nao reconhecido: " & cmd
end run

on identDe(e)
	try
		set ident to value of attribute "AXIdentifier" of e
		if ident is missing value then return ""
		return ident as text
	on error
		return ""
	end try
end identDe

on nomeDoIdent(ident)
	set s to ident
	if s is "" then return ""
	if s contains "AppleIDSettings" and s does not contain "icloud" then return "Conta Apple"
	if s contains "followUpItem" then return "Aviso da barra lateral"
	if s contains "settings.wifi" or s contains "wifi-settings" then return "Wi-Fi"
	if s contains "settings.bluetooth" or s contains "BluetoothSettings" then return "Bluetooth"
	if s contains "settings.network" or s contains "Network-Settings" then return "Rede"
	if s contains "settings.vpn" or s contains "NetworkExtensionSettingsUI" then return "VPN"
	if s contains "settings.battery" or s contains "Battery-Settings" then return "Bateria"
	if s contains "settings.general" or s contains "GeneralSettings" then return "Geral"
	if s contains "settings.accessibility" or s contains "Accessibility-Settings" then return "Acessibilidade"
	if s contains "settings.appearance" or s contains "Appearance-Settings" then return "Aparencia"
	if s contains "settings.controlCenter" or s contains "ControlCenter-Settings" then return "Central de Controle"
	if s contains "settings.wallpaper" or s contains "Wallpaper-Settings" then return "Papel de Parede"
	if s contains "settings.desktopAndDock" or s contains "Desktop-Settings" then return "Mesa e Dock"
	if s contains "settings.siri" or s contains "Siri-Settings" then return "Siri"
	if s contains "settings.search" or s contains "Spotlight-Settings" then return "Spotlight"
	if s contains "settings.displayAndBrightness" or s contains "Displays-Settings" then return "Telas"
	if s contains "settings.notifications" or s contains "Notifications-Settings" then return "Notificacoes"
	if s contains "settings.sounds" or s contains "Sound-Settings" then return "Som"
	if s contains "settings.focus" or s contains "Focus-Settings" then return "Foco"
	if s contains "settings.screenTime" or s contains "Screen-Time-Settings" then return "Tempo de Uso"
	if s contains "settings.lockScreen" or s contains "Lock-Screen-Settings" then return "Tela Bloqueada"
	if s contains "settings.privacy" or s contains "PrivacySecurity" then return "Privacidade e Seguranca"
	if s contains "settings.passcodeAndBiometrics" or s contains "Touch-ID-Settings" then return "Touch ID"
	if s contains "settings.usersAndGroups" or s contains "Users-Groups-Settings" then return "Usuarios e Grupos"
	if s contains "settings.walletAndApplePay" or s contains "WalletSettings" then return "Carteira"
	if s contains "settings.internetAccounts" or s contains "Internet-Accounts-Settings" then return "Contas de Internet"
	if s contains "settings.gameCenter" or s contains "Game-Center-Settings" then return "Game Center"
	if s contains "settings.iCloud" then return "iCloud"
	if s contains "settings.keyboard" or s contains "Keyboard-Settings" then return "Teclado"
	if s contains "Mouse-Settings" then return "Mouse"
	if s contains "settings.trackpad" or s contains "Trackpad-Settings" then return "Trackpad"
	if s contains "settings.printerAndScanner" or s contains "Print-Scan-Settings" then return "Impressoras e Scanners"
	if s contains "Sharing-Settings" then return "Compartilhamento"
	if s contains "Software-Update-Settings" then return "Atualizacao de Software"
	if s contains "settings.Storage" then return "Armazenamento"
	if s contains "LoginItems-Settings" then return "Itens de Inicio"
	return ""
end nomeDoIdent

on ehGenerico(t)
	set g to t
	if g is "" then return true
	ignoring case
		if g is "botao" or g is "botão" then return true
		if g is "celula" or g is "célula" then return true
		if g is "linha de contorno" then return true
		if g is "grupo" or g is "grupo de divisores" then return true
		if g is "area de rolagem" or g is "área de rolagem" then return true
		if g is "texto" or g is "coluna" then return true
		if g is "barra de rolagem" or g is "indicador de valor" then return true
		if g is "divisor" then return true
	end ignoring
	return false
end ehGenerico

on rotuloDe(e)
	set r to ""
	try
		set r to role of e
	on error
		set r to "elemento"
	end try
	if r is "secure text field" or r is "AXSecureTextField" then
		set n to ""
		try
			set n to name of e
			if n is missing value then set n to ""
		end try
		if n is "" then set n to "(sem nome)"
		return r & ": " & n & "  [valor oculto]"
	end if
	set n to ""
	set desc to ""
	set ident to identDe(e)
	set amigavel to nomeDoIdent(ident)
	try
		set n to name of e
		if n is missing value then set n to ""
	end try
	try
		set desc to description of e
		if desc is missing value then set desc to ""
	end try
	set labelText to ""
	if n is not "" and not ehGenerico(n) then
		set labelText to n
	else if amigavel is not "" then
		set labelText to amigavel
	else if desc is not "" and not ehGenerico(desc) then
		set labelText to desc
	end if
	if labelText is "" and ident is "" then return ""
	if labelText is "" then set labelText to ident
	set out to r & ": " & labelText
	if ident is not "" and labelText is not ident and amigavel is "" then
		return out & "  [" & ident & "]"
	end if
	return out
end rotuloDe

on casaCom(e, alvo)
	set n to ""
	set desc to ""
	set ident to identDe(e)
	set amigavel to nomeDoIdent(ident)
	try
		set n to name of e
		if n is missing value then set n to ""
	end try
	try
		set desc to description of e
		if desc is missing value then set desc to ""
	end try
	ignoring case
		if n is alvo or desc is alvo or amigavel is alvo then return "exato"
		if ident is not "" and ident is alvo then return "exato"
	end ignoring
	return ""
end casaCom

on janela()
	tell application "System Events"
		set frontApp to first application process whose frontmost is true
		set appName to name of frontApp
		set winName to "(sem janela)"
		if (count of windows of frontApp) > 0 then
			try
				set winName to name of window 1 of frontApp
				if winName is missing value or winName is "" then set winName to "(sem titulo)"
			end try
		end if
		set out to "app: " & appName & linefeed & "janela: " & winName & linefeed & "elementos:" & linefeed
		if (count of windows of frontApp) is 0 then
			return out & "  (nenhuma janela)"
		end if
		set linhas to {}
		try
			set elems to entire contents of window 1 of frontApp
		on error errMsg
			return out & "  (nao consegui listar os elementos: " & errMsg & ")"
		end try
		repeat with e in elems
			set linha to ""
			try
				set linha to my rotuloDe(e)
			end try
			if linha is not "" then
				set linhaFmt to "  " & linha
				if linhas does not contain linhaFmt then set end of linhas to linhaFmt
			end if
			if (count of linhas) >= 200 then
				set end of linhas to "  ... (lista cortada em 200 itens)"
				exit repeat
			end if
		end repeat
		if (count of linhas) is 0 then
			return out & "  (nenhum elemento com nome visivel)"
		end if
		set oldTID to AppleScript's text item delimiters
		set AppleScript's text item delimiters to linefeed
		set out to out & (linhas as text)
		set AppleScript's text item delimiters to oldTID
		return out
	end tell
end janela

on ativar(appName)
	if appName is "Ajustes" or appName is "Ajustes do Sistema" or appName is "ajustes" then
		set appName to "System Settings"
	end if
	try
		tell application appName to activate
		return "Trouxe para a frente: " & appName
	on error errMsg
		return "Nao consegui ativar " & appName & ": " & errMsg
	end try
end ativar

on clicar(alvo)
	tell application "System Events"
		set frontApp to first application process whose frontmost is true
		set appName to name of frontApp
		if (count of windows of frontApp) is 0 then
			return "Erro: " & appName & " nao tem janela na frente."
		end if
		try
			set elems to entire contents of window 1 of frontApp
		on error errMsg
			return "Erro ao ler a janela de " & appName & ": " & errMsg
		end try
		set escolhido to missing value
		set shown to ""
		repeat with e in elems
			set matchType to ""
			try
				set matchType to my casaCom(e, alvo)
			end try
			if matchType is "exato" then
				set escolhido to e
				set shown to my rotuloDe(e)
				exit repeat
			end if
		end repeat
		if escolhido is missing value then
			return "Nao achei o elemento \"" & alvo & "\" na janela de " & appName & "."
		end if
		if shown is "" then set shown to alvo
		click escolhido
		return "Cliquei em \"" & shown & "\" na janela de " & appName & "."
	end tell
end clicar

on digitar(texto)
	tell application "System Events"
		set frontApp to first application process whose frontmost is true
		set appName to name of frontApp
		keystroke texto
		return "Digitei na janela de " & appName & " (" & (length of texto) & " caracteres)."
	end tell
end digitar
end using terms from
