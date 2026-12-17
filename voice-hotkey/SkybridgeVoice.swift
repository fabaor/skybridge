// Skybridge Voice: global hotkey (default ⌥G) to speak a request to an AI agent app on the Mac.
// Based on the tested GrokBot Voz app, generalized: language, hotkey, target app and options
// come from ~/.skybridge/voice.json.
//
// ⌥G starts listening. ⌥G again (or the Send button) stops, transcribes and delivers the text
// to the target app's message field. Esc (or Cancel) discards. While a reply is being read, Esc stops the voice.
//
// Build: ./build.sh
import AppKit
import AVFoundation
import Speech
import Carbon.HIToolbox
import ApplicationServices

let appName = "Skybridge Voice"
let appVersion = "0.2.0"

// MARK: Config (~/.skybridge/voice.json)

struct Config {
    var locale = "en-US"
    var hotkey = "option+g"
    var targetApp = ""                 // bundle id (preferred) or app name; empty = app in front when dictation starts
    var targetName = "the assistant"   // name shown in the panel and menu
    var promptRole = "AXTextArea"      // Accessibility role of the message field
    var promptDescription = "Prompt"   // Accessibility description of the message field; empty = any element with promptRole
    var submit = true                  // press Return after the text is in the field ("send automatically")
    var speakReplies = true            // read new replies aloud
    var replyMode = "auto"             // auto | articles | text
    var userLabels = ["Você", "You"]   // article mode: authors that are the user, not the bot
    var userLabelPrefixes = ["Enviou mensagem", "Mensagem de"]
    var uiLanguage = ""                // panel language: "pt" or "en"; empty = from locale

    static var path: String {
        ProcessInfo.processInfo.environment["SKYBRIDGE_VOICE_CONFIG"] ?? (NSHomeDirectory() + "/.skybridge/voice.json")
    }

    static func load() -> Config {
        var c = Config()
        guard let data = FileManager.default.contents(atPath: path),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return c }
        if let v = o["locale"] as? String, !v.isEmpty { c.locale = v }
        if let v = o["hotkey"] as? String, !v.isEmpty { c.hotkey = v }
        if let v = o["targetApp"] as? String { c.targetApp = v.trimmingCharacters(in: .whitespaces) }
        if let v = o["targetName"] as? String, !v.isEmpty { c.targetName = v }
        if let v = o["promptRole"] as? String, !v.isEmpty { c.promptRole = v }
        if let v = o["promptDescription"] as? String { c.promptDescription = v }
        if let v = o["submit"] as? Bool { c.submit = v }
        if let v = o["speakReplies"] as? Bool { c.speakReplies = v }
        if let v = o["replyMode"] as? String, ["auto", "articles", "text"].contains(v) { c.replyMode = v }
        if let v = o["userLabels"] as? [String] { c.userLabels = v }
        if let v = o["userLabelPrefixes"] as? [String] { c.userLabelPrefixes = v }
        if let v = o["uiLanguage"] as? String { c.uiLanguage = v }
        return c
    }
}

var config = Config.load()
var pt: Bool { (config.uiLanguage.isEmpty ? config.locale : config.uiLanguage).lowercased().hasPrefix("pt") }
func L(_ p: String, _ e: String) -> String { pt ? p : e }

// Log goes to stderr (LaunchAgent sends it to ~/Library/Logs/skybridge-voice.log). Never logs the dictated text.
let logURL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/skybridge-voice.log")

func log(_ s: String) {
    let line = "\(ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withInternetDateTime])) \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { try? line.write(to: logURL, atomically: true, encoding: .utf8) }
}

// MARK: Accessibility

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func str(_ e: AXUIElement, _ a: String) -> String { attr(e, a) as? String ?? "" }
func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

func targetAppRunning(fallbackPID: pid_t?) -> NSRunningApplication? {
    let t = config.targetApp
    if t.isEmpty {
        guard let pid = fallbackPID else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }
    let byId = NSRunningApplication.runningApplications(withBundleIdentifier: t)
    if let a = byId.first { return a }
    let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    return apps.first { ($0.localizedName ?? "").caseInsensitiveCompare(t) == .orderedSame }
        ?? apps.first { ($0.localizedName ?? "").localizedCaseInsensitiveContains(t) }
}

func appWindow(_ app: AXUIElement) -> AXUIElement? {
    if let w = attr(app, kAXMainWindowAttribute) { return (w as! AXUIElement) }
    return (attr(app, kAXWindowsAttribute) as? [AXUIElement])?.first
}

func walk(_ root: AXUIElement, maxDepth: Int = 45, _ visit: (AXUIElement, Int) -> Bool) {
    var stack: [(AXUIElement, Int)] = [(root, 0)]
    var n = 0
    while let (e, d) = stack.popLast(), n < 8000 {
        n += 1
        if !visit(e, d) { return }
        if d < maxDepth { for c in kids(e).reversed() { stack.append((c, d + 1)) } }
    }
}

func findPrompt(_ win: AXUIElement) -> AXUIElement? {
    var found: AXUIElement?
    walk(win) { e, _ in
        if str(e, kAXRoleAttribute) == config.promptRole
            && (config.promptDescription.isEmpty || str(e, kAXDescriptionAttribute) == config.promptDescription) {
            found = e; return false
        }
        return true
    }
    return found
}

func postKey(_ pid: pid_t, _ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let ev = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        ev.flags = flags
        ev.postToPid(pid)
        usleep(8000)
    }
}

func typeText(_ pid: pid_t, _ text: String) {
    let u = Array(text.utf16)
    var i = 0
    while i < u.count {
        let chunk = Array(u[i..<min(i + 16, u.count)])
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)!
            ev.flags = []
            ev.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            ev.postToPid(pid)
        }
        usleep(15000)
        i += 16
    }
}

func waitModifiersUp() {
    for _ in 0..<50 {
        let f = CGEventSource.flagsState(.combinedSessionState)
        if f.intersection([.maskAlternate, .maskCommand, .maskControl, .maskShift]).isEmpty { return }
        usleep(20000)
    }
}

enum Entrega { case enviado, noCampo(String), falhou(String) }

/// Puts the text in the target app's message field and, if enviar == true, presses Return and checks that the field became empty.
func entregar(_ texto: String, enviar: Bool, fallbackPID: pid_t?, limparDepois: Bool = false) -> Entrega {
    guard AXIsProcessTrusted() else { return .falhou(L("sem permissão de Acessibilidade", "Accessibility permission missing")) }
    guard let app = targetAppRunning(fallbackPID: fallbackPID) else { return .falhou(L("\(config.targetName) não está aberto", "\(config.targetName) is not open")) }
    let pid = app.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    app.unhide()
    AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    app.activate()
    var prompt: AXUIElement?
    for _ in 0..<20 {
        if let w = appWindow(ax) {
            if (attr(w, kAXMinimizedAttribute) as? Bool) == true { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            prompt = findPrompt(w)
        }
        if prompt != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
        usleep(150000)
    }
    guard let campo = prompt else { return .falhou(L("não achei o campo de mensagem", "message field not found")) }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .falhou(L("o app não veio para a frente", "the app did not come to the front")) }
    let antes = clean(str(campo, kAXValueAttribute))
    if !antes.isEmpty { return .falhou(L("o campo já tinha texto; não mexi nele", "the field already had text; left untouched")) }
    AXUIElementSetAttributeValue(campo, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    usleep(150000)
    guard (attr(campo, kAXFocusedAttribute) as? Bool) == true else { return .falhou(L("não consegui pôr o foco no campo", "could not focus the field")) }
    waitModifiersUp()
    typeText(pid, texto)
    var conferiu = false
    for _ in 0..<20 {
        usleep(100000)
        if clean(str(campo, kAXValueAttribute)) == clean(texto) { conferiu = true; break }
    }
    guard conferiu else { return .falhou(L("o texto não chegou inteiro ao campo", "the text did not arrive complete in the field")) }
    if limparDepois {
        postKey(pid, CGKeyCode(kVK_ANSI_A), .maskCommand)
        postKey(pid, CGKeyCode(kVK_Delete))
        usleep(300000)
        return clean(str(campo, kAXValueAttribute)).isEmpty ? .noCampo("conferido e apagado (teste)") : .falhou("teste: não consegui limpar o campo")
    }
    guard enviar else { return .noCampo(L("texto no campo, sem enviar", "text in the field, not sent")) }
    postKey(pid, CGKeyCode(kVK_Return))
    for _ in 0..<20 {
        usleep(100000)
        if clean(str(campo, kAXValueAttribute)).isEmpty { return .enviado }
    }
    return .noCampo(L("apertei Enter mas o texto continuou no campo", "pressed Return but the text stayed in the field"))
}

// MARK: Replies (to read aloud)

struct Msg { let chave: String; let quem: String; let texto: String }

let horaFinal = try! NSRegularExpression(pattern: "\\s\\d{1,2}:\\d{2}(:\\d{2})?$")

func targetWindowAX(fallbackPID: pid_t?) -> AXUIElement? {
    guard let app = targetAppRunning(fallbackPID: fallbackPID), AXIsProcessTrusted() else { return nil }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    return appWindow(ax)
}

/// Message articles: groups with subrole AXDocumentArticle whose title ends with a time, e.g. "Assistant 10:32".
func mensagensArtigos(_ w: AXUIElement) -> [Msg] {
    var out: [Msg] = []
    walk(w) { e, _ in
        guard str(e, kAXSubroleAttribute) == "AXDocumentArticle" else { return true }
        let t = str(e, kAXTitleAttribute)
        let r = NSRange(t.startIndex..., in: t)
        guard let m = horaFinal.firstMatch(in: t, range: r), let rr = Range(m.range, in: t) else { return true }
        let quem = String(t[..<rr.lowerBound])
        var texto = ""
        walk(e) { c, d in
            if d > 0 && str(c, kAXSubroleAttribute) == "AXDocumentArticle" { texto = str(c, kAXTitleAttribute); return false }
            return true
        }
        if texto.hasPrefix(quem + " ") { texto = String(texto.dropFirst(quem.count + 1)) }
        out.append(Msg(chave: t + "|" + texto.prefix(40), quem: quem, texto: texto))
        return true
    }
    return out
}

/// Plain text mode: visible static text and text areas, in tree order.
func mensagensTexto(_ w: AXUIElement) -> [Msg] {
    var out: [Msg] = []
    var i = 0
    walk(w) { e, _ in
        let role = str(e, kAXRoleAttribute)
        if role == "AXStaticText" || role == "AXTextArea" {
            let t = clean(str(e, kAXValueAttribute))
            if t.count >= 2 { i += 1; out.append(Msg(chave: "t\(i):" + t, quem: "", texto: t)) }
        }
        return true
    }
    return out
}

func mensagens(fallbackPID: pid_t?) -> [Msg] {
    guard let w = targetWindowAX(fallbackPID: fallbackPID) else { return [] }
    switch config.replyMode {
    case "articles": return mensagensArtigos(w)
    case "text": return mensagensTexto(w)
    default:
        let a = mensagensArtigos(w)
        return a.isEmpty ? mensagensTexto(w) : a
    }
}

func ehDoBot(_ m: Msg) -> Bool {
    if m.texto.isEmpty { return false }
    if config.userLabels.contains(m.quem) { return false }
    if config.userLabelPrefixes.contains(where: { m.quem.hasPrefix($0) }) { return false }
    return true
}

// MARK: On-screen panel

final class Painel: NSObject {
    let panel: NSPanel
    let titulo = NSTextField(labelWithString: "")
    let texto = NSTextField(wrappingLabelWithString: "")
    let bOk = NSButton(title: "", target: nil, action: nil)
    let bCancel = NSButton(title: "", target: nil, action: nil)
    var onOk: (() -> Void)?
    var onCancel: (() -> Void)?

    override init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 150), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        super.init()
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        let fx = NSVisualEffectView(frame: panel.contentView!.bounds)
        fx.material = .hudWindow; fx.state = .active; fx.wantsLayer = true; fx.layer?.cornerRadius = 16
        fx.autoresizingMask = [.width, .height]
        panel.contentView!.addSubview(fx)
        titulo.font = .boldSystemFont(ofSize: 15)
        texto.font = .systemFont(ofSize: 13); texto.maximumNumberOfLines = 4
        texto.lineBreakMode = .byTruncatingHead
        bOk.target = self; bOk.action = #selector(ok); bOk.bezelStyle = .rounded; bOk.keyEquivalent = ""
        bCancel.target = self; bCancel.action = #selector(cancel); bCancel.bezelStyle = .rounded
        let botoes = NSStackView(views: [bCancel, bOk]); botoes.spacing = 10
        let pilha = NSStackView(views: [titulo, texto, botoes])
        pilha.orientation = .vertical; pilha.alignment = .leading; pilha.spacing = 8
        pilha.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        pilha.frame = fx.bounds; pilha.autoresizingMask = [.width, .height]
        texto.preferredMaxLayoutWidth = 428
        fx.addSubview(pilha)
    }
    @objc func ok() { onOk?() }
    @objc func cancel() { onCancel?() }

    func mostrar(_ t: String, _ corpo: String, ok: String?, cancel: String) {
        titulo.stringValue = t; texto.stringValue = corpo
        bOk.isHidden = ok == nil; bOk.title = ok ?? ""; bCancel.title = cancel
        if let s = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: s.midX - 230, y: s.maxY - 170))
        }
        panel.orderFrontRegardless()
    }
    func corpo(_ s: String) { texto.stringValue = s }
    func esconder() { panel.orderOut(nil) }
}

// MARK: Hotkeys (Carbon, no permission needed)

struct HotkeySpec { let keyCode: UInt32; let modifiers: UInt32; let label: String }

let keyCodes: [String: Int] = [
    "a": kVK_ANSI_A, "s": kVK_ANSI_S, "d": kVK_ANSI_D, "f": kVK_ANSI_F, "h": kVK_ANSI_H, "g": kVK_ANSI_G,
    "z": kVK_ANSI_Z, "x": kVK_ANSI_X, "c": kVK_ANSI_C, "v": kVK_ANSI_V, "b": kVK_ANSI_B, "q": kVK_ANSI_Q,
    "w": kVK_ANSI_W, "e": kVK_ANSI_E, "r": kVK_ANSI_R, "y": kVK_ANSI_Y, "t": kVK_ANSI_T,
    "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
    "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9, "0": kVK_ANSI_0,
    "o": kVK_ANSI_O, "u": kVK_ANSI_U, "i": kVK_ANSI_I, "p": kVK_ANSI_P, "l": kVK_ANSI_L,
    "j": kVK_ANSI_J, "k": kVK_ANSI_K, "n": kVK_ANSI_N, "m": kVK_ANSI_M,
    "space": kVK_Space, "return": kVK_Return,
    "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
    "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
]

func parseHotkey(_ s: String) -> HotkeySpec? {
    var mods = 0
    var key: Int? = nil
    var label = ""
    var keyLabel = ""
    for raw in s.lowercased().split(separator: "+") {
        let p = raw.trimmingCharacters(in: .whitespaces)
        switch p {
        case "option", "opt", "alt", "⌥": mods |= optionKey; label += "⌥"
        case "cmd", "command", "⌘": mods |= cmdKey; label += "⌘"
        case "ctrl", "control", "⌃": mods |= controlKey; label += "⌃"
        case "shift", "⇧": mods |= shiftKey; label += "⇧"
        default:
            guard let k = keyCodes[p] else { return nil }
            key = k; keyLabel = p.uppercased()
        }
    }
    guard let k = key, mods != 0 else { return nil }
    return HotkeySpec(keyCode: UInt32(k), modifiers: UInt32(mods), label: label + keyLabel)
}

var hotkeyHandler: ((UInt32) -> Void)?
var refs: [UInt32: EventHotKeyRef] = [:]

func instalarHandler() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
        var id = EventHotKeyID()
        GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        let n = id.id
        DispatchQueue.main.async { hotkeyHandler?(n) }
        return noErr
    }, 1, &spec, nil, nil)
}

@discardableResult
func registrar(_ id: UInt32, _ key: UInt32, _ mods: UInt32) -> Bool {
    desregistrar(id)
    var ref: EventHotKeyRef?
    let st = RegisterEventHotKey(key, mods, EventHotKeyID(signature: OSType(0x534B4256), id: id), GetApplicationEventTarget(), 0, &ref)
    if st == noErr, let r = ref { refs[id] = r; return true }
    log("falha ao registrar atalho \(id): \(st)")
    return false
}
func desregistrar(_ id: UInt32) { if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) } }

let HK_FALAR: UInt32 = 1, HK_ESC: UInt32 = 2

// MARK: App

final class App: NSObject, NSApplicationDelegate {
    enum Estado { case parado, ouvindo, finalizando, falando }
    var estado = Estado.parado
    let painel = Painel()
    var item: NSStatusItem!
    let engine = AVAudioEngine()
    var req: SFSpeechAudioBufferRecognitionRequest?
    var tarefa: SFSpeechRecognitionTask?
    var transcricao = ""
    var finalizou: (() -> Void)?
    let voz = AVSpeechSynthesizer()
    var vistos = Set<String>()
    var vigiaAte = Date.distantPast
    var vigia: Timer?
    var pendente: [String: String] = [:]
    var alvoPID: pid_t?          // front app when dictation started (used when targetApp is empty)
    var hotkey = parseHotkey(config.hotkey) ?? parseHotkey("option+g")!
    let ud = UserDefaults.standard
    var enviarSozinho: Bool { ud.object(forKey: "enviarSozinho") as? Bool ?? config.submit }
    var lerResposta: Bool { ud.object(forKey: "lerResposta") as? Bool ?? config.speakReplies }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: appName)
        montarMenu()
        painel.onOk = { [weak self] in self?.parar(enviar: true) }
        painel.onCancel = { [weak self] in self?.cancelar() }
        voz.delegate = self
        instalarHandler()
        hotkeyHandler = { [weak self] id in self?.atalho(id) }
        if parseHotkey(config.hotkey) == nil { log("atalho inválido '\(config.hotkey)', usando option+g") }
        if !registrar(HK_FALAR, hotkey.keyCode, hotkey.modifiers) { avisar(L("O atalho \(hotkey.label) já está em uso por outro app.", "The hotkey \(hotkey.label) is already used by another app.")) }
        pedirPermissoes()
        log("\(appName) \(appVersion) iniciado. locale=\(config.locale) hotkey=\(hotkey.label) target=\(config.targetApp.isEmpty ? "(front app)" : config.targetApp)")
    }

    func montarMenu() {
        let m = NSMenu()
        m.addItem(withTitle: L("Falar com \(config.targetName) (\(hotkey.label))", "Talk to \(config.targetName) (\(hotkey.label))"), action: #selector(menuFalar), keyEquivalent: "").target = self
        m.addItem(.separator())
        let a = m.addItem(withTitle: L("Enviar sozinho", "Send automatically"), action: #selector(alternarEnviar), keyEquivalent: ""); a.target = self; a.state = enviarSozinho ? .on : .off
        let b = m.addItem(withTitle: L("Ler a resposta em voz", "Read the reply aloud"), action: #selector(alternarLer), keyEquivalent: ""); b.target = self; b.state = lerResposta ? .on : .off
        let c = m.addItem(withTitle: L("Recarregar configuração", "Reload config"), action: #selector(recarregar), keyEquivalent: ""); c.target = self
        m.addItem(.separator())
        m.addItem(withTitle: L("Sair do \(appName)", "Quit \(appName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = m
    }
    @objc func menuFalar() { atalho(HK_FALAR) }
    @objc func alternarEnviar() { ud.set(!enviarSozinho, forKey: "enviarSozinho"); montarMenu() }
    @objc func alternarLer() { ud.set(!lerResposta, forKey: "lerResposta"); montarMenu() }
    @objc func recarregar() {
        config = Config.load()
        hotkey = parseHotkey(config.hotkey) ?? parseHotkey("option+g")!
        registrar(HK_FALAR, hotkey.keyCode, hotkey.modifiers)
        ud.removeObject(forKey: "enviarSozinho"); ud.removeObject(forKey: "lerResposta")
        montarMenu()
        log("configuração recarregada")
    }

    func pedirPermissoes() {
        AVCaptureDevice.requestAccess(for: .audio) { ok in log("microfone: \(ok)") }
        SFSpeechRecognizer.requestAuthorization { s in log("reconhecimento de fala: \(s.rawValue)") }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        log("acessibilidade: \(AXIsProcessTrustedWithOptions(opts))")
    }

    func avisar(_ s: String) {
        log("aviso: \(s)")
        painel.mostrar(appName, s, ok: nil, cancel: L("Fechar", "Close"))
        painel.onCancel = { [weak self] in self?.painel.esconder(); self?.painel.onCancel = { self?.cancelar() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.estado == .parado { self?.painel.esconder() }
        }
    }

    func atalho(_ id: UInt32) {
        if id == HK_ESC { cancelar(); return }
        switch estado {
        case .parado: ouvir()
        case .falando: pararVoz(); ouvir()
        case .ouvindo: parar(enviar: true)
        case .finalizando: break
        }
    }

    func ouvir() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { avisar(L("Falta permitir o Microfone para o \(appName) (Ajustes > Privacidade e Segurança > Microfone).", "Allow the Microphone for \(appName) (System Settings > Privacy & Security > Microphone).")); return }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { avisar(L("Falta permitir o Reconhecimento de Fala para o \(appName) (Ajustes > Privacidade e Segurança > Reconhecimento de Fala).", "Allow Speech Recognition for \(appName) (System Settings > Privacy & Security > Speech Recognition).")); return }
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: config.locale)), rec.isAvailable else { avisar(L("O reconhecimento de fala (\(config.locale)) não está disponível agora.", "Speech recognition (\(config.locale)) is not available right now.")); return }
        if config.targetApp.isEmpty {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.bundleIdentifier != Bundle.main.bundleIdentifier { alvoPID = front?.processIdentifier }
        }
        vigiaAte = .distantPast
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        if #available(macOS 13.0, *) { r.addsPunctuation = true }
        if rec.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
        req = r
        transcricao = ""
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { avisar(L("Não encontrei entrada de microfone.", "No microphone input found.")); return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { b, _ in r.append(b) }
        engine.prepare()
        do { try engine.start() } catch { avisar(L("Não consegui abrir o microfone: \(error.localizedDescription)", "Could not open the microphone: \(error.localizedDescription)")); input.removeTap(onBus: 0); return }
        tarefa = rec.recognitionTask(with: r) { [weak self] res, err in
            DispatchQueue.main.async {
                guard let self else { return }
                if let res { self.transcricao = res.bestTranscription.formattedString; if self.estado == .ouvindo { self.painel.corpo(self.transcricao) } }
                if res?.isFinal == true || err != nil { let f = self.finalizou; self.finalizou = nil; f?() }
            }
        }
        estado = .ouvindo
        registrar(HK_ESC, UInt32(kVK_Escape), 0)
        item.button?.image = NSImage(systemSymbolName: "mic.circle.fill", accessibilityDescription: L("Ouvindo", "Listening"))
        painel.onCancel = { [weak self] in self?.cancelar() }
        painel.mostrar(L("🎙️ Ouvindo… fale o pedido", "🎙️ Listening… say your request"), "", ok: L("Enviar  \(hotkey.label)", "Send  \(hotkey.label)"), cancel: L("Cancelar  esc", "Cancel  esc"))
        log("ouvindo (no aparelho: \(r.requiresOnDeviceRecognition))")
    }

    func pararAudio() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        req?.endAudio()
    }

    func cancelar() {
        switch estado {
        case .ouvindo, .finalizando:
            finalizou = nil
            pararAudio(); tarefa?.cancel(); tarefa = nil; req = nil
            log("cancelado sem enviar")
        case .falando: pararVoz()
        case .parado: break
        }
        estado = .parado
        fim()
    }

    func fim() {
        desregistrar(HK_ESC)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: appName)
        painel.esconder()
    }

    func parar(enviar: Bool) {
        guard estado == .ouvindo else { return }
        estado = .finalizando
        painel.mostrar(L("⏳ Transcrevendo…", "⏳ Transcribing…"), transcricao, ok: nil, cancel: L("Cancelar  esc", "Cancel  esc"))
        var feito = false
        let concluir = { [weak self] in
            guard let self, !feito, self.estado == .finalizando else { return }
            feito = true
            self.tarefa = nil; self.req = nil
            self.entregarTexto(clean(self.transcricao))
        }
        finalizou = concluir
        pararAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { concluir() }
    }

    func entregarTexto(_ t: String) {
        guard !t.isEmpty else { estado = .parado; fim(); avisar(L("Não ouvi nada. Aperte \(hotkey.label) e tente de novo.", "I didn't hear anything. Press \(hotkey.label) and try again.")); return }
        vistos = Set(mensagens(fallbackPID: alvoPID).map(\.chave))
        let r = entregar(t, enviar: enviarSozinho, fallbackPID: alvoPID)
        estado = .parado
        fim()
        switch r {
        case .enviado:
            log("enviado (\(t.count) caracteres)")
            if lerResposta { vigiar() }
        case .noCampo(let por):
            log("no campo (\(por)) (\(t.count) caracteres)")
            if enviarSozinho { avisar(L("Deixei o texto no campo, sem enviar: \(por). Confira e aperte Enter.", "I left the text in the field, not sent: \(por). Check it and press Return.")) }
        case .falhou(let por):
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
            avisar(L("Não pus o texto no app (\(por)). Ele ficou copiado: cole com ⌘V.", "Could not put the text in the app (\(por)). It was copied: paste with ⌘V."))
        }
    }

    // Reads new bot replies aloud for up to 10 minutes after sending.
    func vigiar() {
        vigiaAte = Date().addingTimeInterval(600)
        pendente = [:]
        vigia?.invalidate()
        vigia = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard let self else { return }
            if Date() > self.vigiaAte { t.invalidate(); return }
            if self.estado == .ouvindo || self.estado == .finalizando { return }
            for m in mensagens(fallbackPID: self.alvoPID) where !self.vistos.contains(m.chave) {
                if !ehDoBot(m) { self.vistos.insert(m.chave); continue }
                if self.pendente[m.chave] == m.texto {   // text stopped changing
                    self.vistos.insert(m.chave); self.pendente[m.chave] = nil
                    self.falar(m.texto)
                } else { self.pendente[m.chave] = m.texto }
            }
        }
    }

    func falar(_ s: String) {
        let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: config.locale)
        voz.speak(u)
        if estado == .parado {
            estado = .falando
            registrar(HK_ESC, UInt32(kVK_Escape), 0)
            painel.onCancel = { [weak self] in self?.cancelar() }
            painel.mostrar(L("🔊 Lendo a resposta", "🔊 Reading the reply"), s, ok: nil, cancel: L("Parar  esc", "Stop  esc"))
        }
        log("lendo resposta (\(s.count) caracteres)")
    }

    func pararVoz() { voz.stopSpeaking(at: .immediate); estado = .parado; fim() }
}

extension App: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { if self.estado == .falando && !s.isSpeaking { self.estado = .parado; self.fim() } }
    }
}

// MARK: Command-line test modes

let args = CommandLine.arguments
if args.count >= 2 && (args[1] == "--help" || args[1] == "-h" || args[1] == "--version") {
    print("\(appName) \(appVersion)")
    print("usage: SkybridgeVoice [--transcrever file.aiff] [--entregar \"text\" [--enviar] [--limpar]] [--mensagens]")
    print("config: \(Config.path)")
    exit(0)
} else if args.count >= 3 && args[1] == "--transcrever" {
    let st = SFSpeechRecognizer.authorizationStatus()
    print("autorizacao_fala=\(st.rawValue)")
    if st != .authorized {
        let sem = DispatchSemaphore(value: 0)
        SFSpeechRecognizer.requestAuthorization { s in print("pedido=\(s.rawValue)"); sem.signal() }
        sem.wait()
    }
    guard let rec = SFSpeechRecognizer(locale: Locale(identifier: config.locale)) else { print("sem reconhecedor \(config.locale)"); exit(1) }
    print("no_aparelho=\(rec.supportsOnDeviceRecognition)")
    let r = SFSpeechURLRecognitionRequest(url: URL(fileURLWithPath: args[2]))
    if #available(macOS 13.0, *) { r.addsPunctuation = true }
    if rec.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
    rec.recognitionTask(with: r) { res, err in
        if let err { print("erro=\(err.localizedDescription)"); exit(1) }
        if let res, res.isFinal { print("texto=\(res.bestTranscription.formattedString)"); exit(0) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("tempo esgotado"); exit(1) }
    RunLoop.main.run()
} else if args.count >= 3 && args[1] == "--entregar" {
    let r = entregar(args[2], enviar: args.contains("--enviar"), fallbackPID: nil, limparDepois: args.contains("--limpar"))
    print(r)
    exit(0)
} else if args.count >= 2 && args[1] == "--mensagens" {
    for m in mensagens(fallbackPID: nil).suffix(4) { print(ehDoBot(m) ? "BOT" : "---", m.quem, "|", m.texto.prefix(70)) }
    exit(0)
} else {
    if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").count > 1 { exit(0) }
    let app = NSApplication.shared
    let d = App()
    app.delegate = d
    app.setActivationPolicy(.accessory)
    app.run()
}

