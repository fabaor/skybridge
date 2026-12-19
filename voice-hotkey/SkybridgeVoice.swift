// Skybridge Voice: global hotkey (default ⌥G) to speak a request to an AI agent app on the Mac.
// Based on the tested GrokBot Voz app, generalized: language, hotkey, target app and options
// come from ~/.skybridge/voice.json.
//
// ⌥G starts listening. ⌥G again (or the Send button) stops, transcribes and delivers the text
// to the target app's message field. Esc (or Cancel) discards. While a reply is being read, Esc stops the voice.
//
// v0.3.0: voice routing ("Chefe, ..." / "fala pro Programador ...") switches to another chat of the target app
// with its quick-switch shortcut (default ⌘K) before sending, and spoken modifiers ("sem voz", "com voz")
// plus replyReadMode control whether the reply is read aloud.
//
// Build: ./build.sh
import AppKit
import AVFoundation
import Speech
import Carbon.HIToolbox
import ApplicationServices

let appName = "Skybridge Voice"
let appVersion = "0.3.0"

// MARK: Config (~/.skybridge/voice.json)

/// How long new replies are read aloud after sending.
enum ModoLeitura: String, CaseIterable {
    case nextOnly = "next_only"   // only the next reply
    case window = "window"        // any new reply for up to 10 minutes (v0.2.0 behavior)
    case off = "off"              // silent
}

/// A chat that can be addressed by voice.
struct Rota {
    let name: String        // shown in the panel, e.g. "Chefe"
    let query: String       // text typed in the quick switch; empty = name
    let aliases: [String]   // other ways to say it, e.g. ["chefe", "o chefe"]
    let speak: Bool?        // nil = follow replyReadMode; true/false = default for this chat
    var busca: String { query.isEmpty ? name : query }
}

struct Roteamento {
    var enabled = false                 // only on when the "routing" block exists (v0.2.0 configs stay unchanged)
    var switchShortcut = "cmd+k"        // shortcut that opens the quick switch in the target app
    var openPaletteDelayMs = 260        // wait after the shortcut, before typing the search
    var queryDelayMs = 250              // wait after typing the search, before Return
    var selectResultDelayMs = 420       // wait after Return, for the chat to open and focus the message field
    var allowDynamicTargets = true     // "fala pro <nome>" also works for names not in routes (uses the spoken name)
    var routes: [Rota] = []
}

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
    var replyReadMode: ModoLeitura? = nil   // next_only | window | off; nil = speakReplies ? window : off (v0.2.0 behavior)
    var routing = Roteamento()
    var autoSendSilenceSeconds: Double = 0   // send automatically after this many seconds without new transcription; 0 = off
    var continuousConversation = false       // after ⌥G, keep listening again after each reply until Esc or an end phrase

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
        if let v = o["replyReadMode"] as? String, let m = ModoLeitura(rawValue: v) { c.replyReadMode = m }
        if let r = o["routing"] as? [String: Any] {
            var rt = Roteamento()
            rt.enabled = (r["enabled"] as? Bool) ?? true
            if let v = r["switchShortcut"] as? String, !v.isEmpty { rt.switchShortcut = v }
            if let v = r["openPaletteDelayMs"] as? Int, v >= 0 { rt.openPaletteDelayMs = v }
            if let v = r["queryDelayMs"] as? Int, v >= 0 { rt.queryDelayMs = v }
            if let v = r["selectResultDelayMs"] as? Int, v >= 0 { rt.selectResultDelayMs = v }
            if let v = r["allowDynamicTargets"] as? Bool { rt.allowDynamicTargets = v }
            for item in (r["routes"] as? [[String: Any]]) ?? [] {
                guard let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
                let query = ((item["query"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
                let aliases = ((item["aliases"] as? [String]) ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                rt.routes.append(Rota(name: name, query: query, aliases: aliases, speak: item["speak"] as? Bool))
            }
            c.routing = rt
        }
        if let v = o["autoSendSilenceSeconds"] as? NSNumber { c.autoSendSilenceSeconds = max(0, v.doubleValue) }
        if let v = o["continuousConversation"] as? Bool { c.continuousConversation = v }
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

/// Collapses every run of whitespace (including NBSP and line breaks) into one space, and trims.
func normalizarEspacos(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{00A0}", with: " ")
        .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        .joined(separator: " ")
}

/// True if the field content `lido` can be accepted as the expected text (tolerant to whitespace
/// differences and to long texts that Accessibility reports incompletely).
func textoChegou(_ lido: String, _ esperado: String) -> Bool {
    let l = normalizarEspacos(lido)
    let e = normalizarEspacos(esperado)
    if l.isEmpty || e.isEmpty { return false }
    if l == e { return true }
    if l.count >= Int((Double(e.count) * 0.85).rounded(.up)) && e.hasPrefix(String(l.prefix(40))) { return true }
    if e.count >= 40 && l.hasPrefix(String(e.prefix(40))) { return true }
    return false
}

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
    var lido = ""
    for _ in 0..<20 {   // up to ~2 s, for long texts that Electron shows with delay
        usleep(100000)
        lido = str(campo, kAXValueAttribute)
        if textoChegou(lido, texto) { conferiu = true; break }
    }
    if conferiu && normalizarEspacos(lido) != normalizarEspacos(texto) {
        log("texto aceito com diferença: esperado=\(normalizarEspacos(texto).count), lido=\(normalizarEspacos(lido).count)")
    }
    guard conferiu else {
        let ne = normalizarEspacos(texto).count, nl = normalizarEspacos(lido).count
        log("texto não conferido no campo: esperado=\(ne), lido=\(nl)")
        return .falhou(L("o texto não chegou inteiro ao campo (esperado=\(ne), lido=\(nl))", "the text did not arrive complete in the field (expected=\(ne), read=\(nl))"))
    }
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

struct AtalhoApp { let code: CGKeyCode; let flags: CGEventFlags }

/// "cmd+k" -> key code + flags, for shortcuts sent to the target app (unlike the global hotkey, no modifier is required).
func parseAtalhoApp(_ s: String) -> AtalhoApp? {
    var flags: CGEventFlags = []
    var key: Int? = nil
    for raw in s.lowercased().split(separator: "+") {
        let p = raw.trimmingCharacters(in: .whitespaces)
        switch p {
        case "option", "opt", "alt", "⌥": flags.insert(.maskAlternate)
        case "cmd", "command", "⌘": flags.insert(.maskCommand)
        case "ctrl", "control", "⌃": flags.insert(.maskControl)
        case "shift", "⇧": flags.insert(.maskShift)
        default:
            guard let k = keyCodes[p] else { return nil }
            key = k
        }
    }
    guard let k = key else { return nil }
    return AtalhoApp(code: CGKeyCode(k), flags: flags)
}

func ms(_ n: Int) { if n > 0 { usleep(useconds_t(n) * 1000) } }

/// Brings the target app to the front and opens the chat `busca` with the quick-switch shortcut:
/// shortcut, wait, type the search, wait, Return, wait. Returns nil on success or the reason it failed.
func trocarChat(_ busca: String, fallbackPID: pid_t?) -> String? {
    let r = config.routing
    guard AXIsProcessTrusted() else { return L("sem permissão de Acessibilidade", "Accessibility permission missing") }
    guard let atalho = parseAtalhoApp(r.switchShortcut) else { return L("atalho de troca inválido: \(r.switchShortcut)", "invalid switch shortcut: \(r.switchShortcut)") }
    guard let app = targetAppRunning(fallbackPID: fallbackPID) else { return L("\(config.targetName) não está aberto", "\(config.targetName) is not open") }
    let pid = app.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    app.unhide()
    AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    app.activate()
    for _ in 0..<20 {
        if let w = appWindow(ax) {
            if (attr(w, kAXMinimizedAttribute) as? Bool) == true { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
        usleep(150000)
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return L("o app não veio para a frente", "the app did not come to the front") }
    waitModifiersUp()
    postKey(pid, atalho.code, atalho.flags)
    ms(r.openPaletteDelayMs)
    typeText(pid, busca)
    ms(r.queryDelayMs)
    postKey(pid, CGKeyCode(kVK_Return))
    ms(r.selectResultDelayMs)
    return nil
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

// MARK: Voice commands: routing and spoken reply modifiers (v0.3.0)

/// Lowercase, no accents: "Programadôr," keeps its punctuation here; punctuation is removed per word.
func dobrar(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
}

let apararPontuacao = CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines)

struct Palavra { let orig: String; let norm: String }

/// Splits on whitespace. norm = folded word without punctuation at its edges ("" for a punctuation-only word).
func palavras(_ s: String) -> [Palavra] {
    s.split(whereSeparator: { $0.isWhitespace }).map { w in
        let o = String(w)
        return Palavra(orig: o, norm: dobrar(o).trimmingCharacters(in: apararPontuacao))
    }
}

func juntar(_ ps: ArraySlice<Palavra>) -> String { ps.map(\.orig).joined(separator: " ") }

/// Removes leading punctuation and spaces left after a routing prefix ("Chefe, oi" -> "oi").
func limparMensagem(_ s: String) -> String {
    var ps = palavras(s)
    while let f = ps.first, f.norm.isEmpty { ps.removeFirst() }
    let t = juntar(ps[...])
    return String(t.drop(while: { ch in ch.unicodeScalars.allSatisfy { apararPontuacao.contains($0) } }))
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Removes a comma/colon left at the end after a trailing modifier ("Qual a agenda, sem voz" -> "Qual a agenda").
/// A final ".", "?" or "!" is kept.
func limparFim(_ s: String) -> String {
    var t = s
    while let last = t.last, last == "," || last == ":" || last == ";" || last.isWhitespace { t.removeLast() }
    return t
}

enum Fala { case muda, alta }

// Modifier phrases, compared word by word on normalized words. Longest first.
let modificadores: [(frase: [String], fala: Fala)] = [
    (["read", "aloud"], .alta), (["le", "pra", "mim"], .alta), (["le", "para", "mim"], .alta),
    (["em", "voz", "alta"], .alta), (["com", "voz"], .alta), (["speak"], .alta),
    (["sem", "voz"], .muda), (["no", "mudo"], .muda), (["nao", "le"], .muda), (["nao", "leia"], .muda),
    (["no", "voice"], .muda), (["silencioso"], .muda), (["silenciosa"], .muda), (["silent"], .muda),
]

func casa(_ ps: [Palavra], _ i: Int, _ frase: [String]) -> Bool {
    guard i >= 0, i + frase.count <= ps.count else { return false }
    for (k, w) in frase.enumerated() where ps[i + k].norm != w { return false }
    return true
}

/// Removes spoken modifiers at the start and at the end ("sem voz", "com voz", ...). The last one found wins.
func tirarModificadores(_ ps: [Palavra]) -> ([Palavra], Fala?) {
    var ws = ps.filter { !$0.norm.isEmpty || $0.orig.contains(where: { $0.isLetter || $0.isNumber }) }
    var fala: Fala? = nil
    var mudou = true
    while mudou && !ws.isEmpty {
        mudou = false
        for m in modificadores where casa(ws, 0, m.frase) {
            fala = m.fala; ws.removeFirst(m.frase.count); mudou = true; break
        }
        if mudou { continue }
        for m in modificadores where casa(ws, ws.count - m.frase.count, m.frase) {
            fala = m.fala; ws.removeLast(m.frase.count); mudou = true; break
        }
    }
    return (ws, fala)
}

struct Verbo {
    let frase: [String]
    let troca: Bool          // navigation verb: the phrase usually only switches chat
    let soLista: Bool        // routes only to configured route names/aliases (never dynamic targets)
    let prepObrigatoria: Bool // needs a preposition before the target ("vai pro Postador", not "vai embora")
}

func vb(_ s: String, troca: Bool = false, soLista: Bool = false, prep: Bool = false) -> Verbo {
    Verbo(frase: s.split(separator: " ").map(String.init), troca: troca, soLista: soLista, prepObrigatoria: prep)
}

// Routing verbs (imperative and infinitive). Longer phrases are tried first.
let verbos: [Verbo] = [
    // navigation, dynamic targets allowed
    vb("troca", troca: true), vb("trocar", troca: true), vb("muda", troca: true), vb("mudar", troca: true),
    vb("passa", troca: true), vb("passar", troca: true),
    // navigation, configured names only (common in ordinary requests: "abre o Chrome", "vai pro site")
    vb("vai", troca: true, soLista: true, prep: true), vb("ir", troca: true, soLista: true, prep: true),
    vb("coloca", troca: true, soLista: true, prep: true), vb("colocar", troca: true, soLista: true, prep: true),
    vb("abre", troca: true, soLista: true), vb("abrir", troca: true, soLista: true),
    vb("entra", troca: true, soLista: true, prep: true), vb("entrar", troca: true, soLista: true, prep: true),
    // conversation
    vb("fala"), vb("falar"), vb("conversa"), vb("conversar"), vb("manda"), vb("mandar"),
    vb("envia"), vb("enviar"), vb("pergunta"), vb("perguntar"), vb("avisa"), vb("avisar"),
    vb("chama"), vb("chamar"), vb("diz"), vb("dizer"), vb("pede"), vb("pedir"),
    // English
    vb("tell"), vb("ask"), vb("send to"), vb("talk to"),
    vb("switch to", troca: true), vb("go to", troca: true, soLista: true), vb("open", troca: true, soLista: true),
]

// Prepositions/articles between the verb and the target, longest first.
let preposicoes: [[String]] = [
    ["para", "o"], ["para", "a"], ["com", "o"], ["com", "a"],
    ["pro"], ["pra"], ["para"], ["com"], ["no"], ["na"], ["ao"], ["o"], ["a"], ["the"],
]

/// Optional openings dropped only when a valid routing command follows.
let aberturas: [[String]] = [
    ["e", "ai"], ["bom", "dia"], ["boa", "tarde"], ["boa", "noite"], ["por", "favor"],
    ["da", "pra"], ["da", "para"], ["tem", "como"], ["can", "you"], ["could", "you"], ["i", "want", "to"],
    ["ola"], ["oi"], ["ei"], ["opa"], ["pfv"], ["voce"], ["vc"], ["consegue"], ["pode"], ["poderia"],
    ["quero"], ["queria"], ["preciso"], ["vamos"], ["bora"], ["me"],
    ["hi"], ["hello"], ["hey"], ["please"],
]

/// Removes spoken modifiers only at the start of the words.
func tirarModificadoresDoInicio(_ ps: [Palavra]) -> ([Palavra], Fala?) {
    var ws = ps
    var fala: Fala? = nil
    var mudou = true
    while mudou && !ws.isEmpty {
        mudou = false
        for m in modificadores where casa(ws, 0, m.frase) {
            fala = m.fala; ws.removeFirst(m.frase.count); mudou = true; break
        }
    }
    return (ws, fala)
}

/// Drops stacked openings at ps[i...]. Returns the new index and how many openings were dropped.
func pularAberturas(_ ps: [Palavra], _ inicio: Int) -> (Int, Int) {
    var i = inicio
    var n = 0
    var mudou = true
    while mudou && i < ps.count {
        mudou = false
        for a in aberturas.sorted(by: { $0.count > $1.count }) where casa(ps, i, a) {
            // an opening must not swallow the whole sentence
            if i + a.count < ps.count { i += a.count; n += 1; mudou = true }
            break
        }
    }
    return (i, n)
}

/// Words that are never a dynamic target ("ask me ...", "tell him ...").
let naoAlvo: Set<String> = ["me", "mim", "him", "her", "them", "us", "you", "ele", "ela", "eles", "voce", "nos", "isso", "isto"]

struct Comando {
    var mensagem: String          // text to send (routing prefix and modifiers removed)
    var rota: Rota?               // chat to switch to, nil = current chat
    var alvoDinamico = false      // rota built from a spoken name not in routes
    var fala: Fala?               // spoken modifier, nil = none
    var soTrocar: Bool { rota != nil && mensagem.isEmpty }
}

/// Finds the longest route name/alias that matches whole words at ps[i...]. Returns the route and word count.
func acharRota(_ ps: [Palavra], _ i: Int, _ rotas: [Rota]) -> (Rota, Int)? {
    var melhor: (Rota, Int)? = nil
    for r in rotas {
        for nome in [r.name] + r.aliases {
            let ns = palavras(nome).map(\.norm).filter { !$0.isEmpty }
            guard !ns.isEmpty, casa(ps, i, ns) else { continue }
            if melhor == nil || ns.count > melhor!.1 { melhor = (r, ns.count) }
        }
    }
    return melhor
}

/// True if the word ends with a comma, colon, semicolon or similar separator.
func terminaSeparador(_ w: Palavra) -> Bool {
    guard let last = w.orig.unicodeScalars.last else { return false }
    return [",", ":", ";", ".", "!", "?", "…"].contains(String(last))
}

/// Tries to read a routing command starting at ws[s]. Returns nil if there is none.
func acharRoteamento(_ ws: [Palavra], _ s: Int, _ r: Roteamento) -> Comando? {
    guard s < ws.count else { return nil }
    func resto(_ from: Int) -> String { limparFim(limparMensagem(juntar(ws[min(from, ws.count)...]))) }

    // 1) Direct prefix: a configured route name/alias ("Chefe, ...", "Programador qual ...").
    if let (rota, n) = acharRota(ws, s, r.routes) {
        return Comando(mensagem: resto(s + n), rota: rota)
    }

    // 2) Verb prefix: "fala pro <alvo> ...", "trocar para o <alvo>", "tell <alvo> ...".
    for v in verbos.sorted(by: { $0.frase.count > $1.frase.count }) where casa(ws, s, v.frase) {
        var i = s + v.frase.count
        guard i < ws.count else { return nil }
        var temPrep = false
        for p in preposicoes where casa(ws, i, p) && i + p.count < ws.count {
            i += p.count; temPrep = true; break
        }
        if v.prepObrigatoria && !temPrep { return nil }
        if let (rota, n) = acharRota(ws, i, r.routes) {
            return Comando(mensagem: resto(i + n), rota: rota)
        }
        guard !v.soLista, r.allowDynamicTargets, !naoAlvo.contains(ws[i].norm) else { return nil }
        // Dynamic target: up to a separator ("fala pro João, ..."), the whole rest for navigation verbs,
        // otherwise the first word only.
        var fim = i + 1
        if let k = (i..<ws.count).first(where: { terminaSeparador(ws[$0]) }) { fim = k + 1 }
        else if v.troca { fim = ws.count }
        let nome = juntar(ws[i..<fim]).trimmingCharacters(in: apararPontuacao)
        guard !nome.isEmpty else { return nil }
        return Comando(mensagem: resto(fim), rota: Rota(name: nome, query: nome, aliases: [], speak: nil), alvoDinamico: true)
    }
    return nil
}

func analisarComando(_ texto: String, routing r: Roteamento) -> Comando {
    let (ws, fala) = tirarModificadores(palavras(texto))
    // Without routing, the phrase stays as dictated, except spoken modifiers.
    let intacta = fala == nil ? clean(texto) : limparFim(limparMensagem(juntar(ws[...])))
    var cmd = Comando(mensagem: intacta, rota: nil, fala: fala)
    guard r.enabled, !ws.isEmpty else { return cmd }

    if var achado = acharRoteamento(ws, 0, r) {
        achado.fala = fala
        return comModificadorDepoisDoPrefixo(achado)
    }
    // Openings ("olá", "por favor", "você consegue"...) are dropped only if a valid routing command follows.
    var (i, n) = pularAberturas(ws, 0)
    var fala2 = fala
    // Modifier between the opening and the command ("oi, sem voz, troca pro Chefe").
    if n > 0, i < ws.count {
        let (semMod, f) = tirarModificadoresDoInicio(Array(ws[i...]))
        if let f {
            fala2 = f
            i = ws.count - semMod.count
            let (j, m) = pularAberturas(ws, i)
            i = j; n += m
        }
    }
    if n > 0, var achado = acharRoteamento(ws, i, r) {
        achado.fala = fala2
        return comModificadorDepoisDoPrefixo(achado)
    }
    return cmd
}

/// Modifier right after the routing prefix ("Postador, sem voz, prepara o post").
func comModificadorDepoisDoPrefixo(_ c: Comando) -> Comando {
    var cmd = c
    guard cmd.rota != nil, !cmd.mensagem.isEmpty else { return cmd }
    let (restoMsg, f2) = tirarModificadores(palavras(cmd.mensagem))
    if let f2 {
        cmd.fala = f2
        cmd.mensagem = limparFim(limparMensagem(juntar(restoMsg[...])))
    }
    return cmd
}

// Phrases that end a continuous conversation (compared without case, accents or punctuation).
let frasesEncerrar = ["encerrar conversa", "encerrar voz", "encerrar a conversa", "parar de ouvir", "parar conversa",
                     "desligar voz", "desligar a voz", "chega por hoje", "stop listening", "end conversation"]

func ehEncerrarConversa(_ t: String) -> Bool {
    let n = palavras(t).map(\.norm).filter { !$0.isEmpty }.joined(separator: " ")
    return frasesEncerrar.contains(n)
}

// MARK: App

final class App: NSObject, NSApplicationDelegate {
    enum Estado { case parado, ouvindo, finalizando, falando }
    var sessaoContinuaAtiva = false
    var reabrir: DispatchWorkItem?
    var esperaContinua: Timer?
    var esperaDesde = Date()
    var lendoNestaRodada = false
    var falasNaFila = 0                 // utterances queued/being spoken
    var inicioFala = Date.distantPast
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
    var trocouChatAgora = false
    var alvoPID: pid_t?          // front app when dictation started (used when targetApp is empty)
    var hotkey = parseHotkey(config.hotkey) ?? parseHotkey("option+g")!
    let ud = UserDefaults.standard
    var enviarSozinho: Bool { ud.object(forKey: "enviarSozinho") as? Bool ?? config.submit }
    var modoContinuo: Bool { ud.object(forKey: "continuousConversation") as? Bool ?? config.continuousConversation }
    var timerSilencio: Timer?
    var ultimaTranscricao = ""        // last transcription seen while listening, to detect changes
    /// Seconds of silence before sending automatically (0 = off). Menu choice overrides the config; if the config has no value, the menu uses 3 s.
    var segundosAutoEnvioMenu: Double { config.autoSendSilenceSeconds > 0 ? config.autoSendSilenceSeconds : 3 }
    var segundosAutoEnvio: Double {
        if let b = ud.object(forKey: "autoSendSilencio") as? Bool { return b ? segundosAutoEnvioMenu : 0 }
        return config.autoSendSilenceSeconds
    }
    func textoSegundos(_ s: Double) -> String {
        let n = s == s.rounded() ? String(Int(s)) : String(format: "%.1f", s)
        return n + "s"
    }

    func cancelarTimerSilencio() {
        timerSilencio?.invalidate()
        timerSilencio = nil
    }

    /// Silence needed before sending automatically. In a continuous session, 3 s if auto send is off.
    var segundosSilencioEfetivo: Double {
        let s = segundosAutoEnvio
        if s > 0 { return s }
        return sessaoContinuaAtiva ? 3 : 0
    }

    /// Called on the main queue for every recognition result while listening.
    func transcricaoMudou() {
        let t = clean(transcricao)
        guard t != ultimaTranscricao else { return }
        ultimaTranscricao = t
        cancelarTimerSilencio()
        let seg = segundosSilencioEfetivo
        guard seg > 0, estado == .ouvindo, !t.isEmpty else { return }   // arms only after some text was captured
        timerSilencio = Timer.scheduledTimer(withTimeInterval: seg, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.timerSilencio = nil
            guard self.estado == .ouvindo, !clean(self.transcricao).isEmpty, self.segundosSilencioEfetivo > 0 else { return }
            log("envio automático após \(self.textoSegundos(seg)) de silêncio")
            self.parar(enviar: true)
        }
    }

    /// Menu choice > replyReadMode > (speakReplies ? window : off). The old "lerResposta" toggle is still honoured if set.
    var modoLeitura: ModoLeitura {
        if let s = ud.string(forKey: "replyReadMode"), let m = ModoLeitura(rawValue: s) { return m }
        if let b = ud.object(forKey: "lerResposta") as? Bool { return b ? (config.replyReadMode ?? .window) : .off }
        if let m = config.replyReadMode { return m }
        return config.speakReplies ? .window : .off
    }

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
        log("\(appName) \(appVersion) iniciado. locale=\(config.locale) hotkey=\(hotkey.label) target=\(config.targetApp.isEmpty ? "(front app)" : config.targetApp) autoSend=\(segundosAutoEnvio > 0 ? textoSegundos(segundosAutoEnvio) : "off") continuo=\(modoContinuo ? "on" : "off")")
    }


    // MARK: Continuous conversation

    func cancelarReabrir() {
        reabrir?.cancel(); reabrir = nil
        esperaContinua?.invalidate(); esperaContinua = nil
    }

    /// Reopens the microphone after `atraso` seconds if the continuous session is still active and nothing else is going on.
    func agendarReabrir(_ atraso: Double) {
        guard sessaoContinuaAtiva else { return }
        reabrir?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.sessaoContinuaAtiva, self.estado == .parado else { return }
            self.reabrir = nil
            log("conversa contínua: reabrindo o microfone")
            self.ouvir()
        }
        reabrir = w
        DispatchQueue.main.asyncAfter(deadline: .now() + atraso, execute: w)
    }

    func encerrarSessaoContinua() {
        sessaoContinuaAtiva = false
        cancelarReabrir()
        cancelarTimerSilencio()
        if estado == .ouvindo || estado == .finalizando {
            finalizou = nil
            pararAudio(); tarefa?.cancel(); tarefa = nil; req = nil
        }
        if estado == .falando { voz.stopSpeaking(at: .immediate) }
        vigia?.invalidate(); vigiaAte = .distantPast
        estado = .parado
        fim()
        log("conversa contínua encerrada")
        painel.mostrar(L("Conversa encerrada", "Conversation ended"), L("Aperte \(hotkey.label) para começar de novo.", "Press \(hotkey.label) to start again."), ok: nil, cancel: L("Fechar", "Close"))
        painel.onCancel = { [weak self] in self?.painel.esconder(); self?.painel.onCancel = { self?.cancelar() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.estado == .parado && self?.sessaoContinuaAtiva == false { self?.painel.esconder() }
        }
    }

    /// After sending with spoken replies: waits for the reply to be read (microphone stays off meanwhile).
    /// If no reply shows up within 120 s, listens again anyway.
    func esperarLeituraContinua() {
        esperaContinua?.invalidate()
        esperaDesde = Date()
        lendoNestaRodada = false
        esperaContinua = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self else { return }
            if !self.sessaoContinuaAtiva { t.invalidate(); self.esperaContinua = nil; return }
            if self.estado == .falando {
                if !self.voz.isSpeaking && Date().timeIntervalSince(self.inicioFala) > 1.5 {
                    t.invalidate(); self.esperaContinua = nil
                    self.leituraTerminou("leitura concluída (fallback)")
                    if self.sessaoContinuaAtiva && self.reabrir == nil { self.agendarReabrir(0.6) }
                    return
                }
                self.lendoNestaRodada = true
                return
            }
            if self.lendoNestaRodada && self.estado == .parado && !self.voz.isSpeaking {
                t.invalidate(); self.esperaContinua = nil
                self.agendarReabrir(0.8)
            } else if Date().timeIntervalSince(self.esperaDesde) > 120 && self.estado == .parado {
                t.invalidate(); self.esperaContinua = nil
                log("conversa contínua: nenhuma resposta lida em 120 s")
                self.agendarReabrir(0.5)
            }
        }
    }

    /// After sending with silent replies: waits until a new bot reply arrives and stops changing, or 45 s, then listens again.
    func esperarRespostaSilenciosa() {
        esperaContinua?.invalidate()
        esperaDesde = Date()
        pendente = [:]
        esperaContinua = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard let self else { return }
            if !self.sessaoContinuaAtiva { t.invalidate(); self.esperaContinua = nil; return }
            if self.estado != .parado { return }
            var chegou = false
            for m in mensagens(fallbackPID: self.alvoPID) where !self.vistos.contains(m.chave) {
                if !ehDoBot(m) { self.vistos.insert(m.chave); continue }
                if self.pendente[m.chave] == m.texto { chegou = true } else { self.pendente[m.chave] = m.texto }
            }
            if chegou || Date().timeIntervalSince(self.esperaDesde) > 45 {
                t.invalidate(); self.esperaContinua = nil
                self.agendarReabrir(chegou ? 0.8 : 0.1)
            }
        }
    }

    func montarMenu() {
        let m = NSMenu()
        m.addItem(withTitle: L("Falar com \(config.targetName) (\(hotkey.label))", "Talk to \(config.targetName) (\(hotkey.label))"), action: #selector(menuFalar), keyEquivalent: "").target = self
        m.addItem(.separator())
        let a = m.addItem(withTitle: L("Enviar sozinho", "Send automatically"), action: #selector(alternarEnviar), keyEquivalent: ""); a.target = self; a.state = enviarSozinho ? .on : .off
        let seg = textoSegundos(segundosAutoEnvioMenu)
        let ae = m.addItem(withTitle: L("Envio automático após \(seg) de silêncio", "Send automatically after \(seg) of silence"), action: #selector(alternarAutoEnvio), keyEquivalent: "")
        ae.target = self; ae.state = segundosAutoEnvio > 0 ? .on : .off
        let leitura = NSMenuItem(title: L("Leitura da resposta", "Reply reading"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let atual = modoLeitura
        for modo in ModoLeitura.allCases {
            let it = sub.addItem(withTitle: nomeModo(modo), action: #selector(escolherLeitura(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = modo.rawValue
            it.state = modo == atual ? .on : .off
        }
        leitura.submenu = sub
        m.addItem(leitura)
        let cc = m.addItem(withTitle: L("Modo conversa contínua", "Continuous conversation"), action: #selector(alternarContinuo), keyEquivalent: "")
        cc.target = self; cc.state = modoContinuo ? .on : .off
        let c = m.addItem(withTitle: L("Recarregar configuração", "Reload config"), action: #selector(recarregar), keyEquivalent: ""); c.target = self
        m.addItem(.separator())
        m.addItem(withTitle: L("Sair do \(appName)", "Quit \(appName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = m
    }
    func nomeModo(_ m: ModoLeitura) -> String {
        switch m {
        case .nextOnly: return L("Só a próxima resposta", "Only the next reply")
        case .window: return L("Respostas novas por 10 minutos", "New replies for 10 minutes")
        case .off: return L("Silencioso (não ler)", "Silent (don't read)")
        }
    }
    @objc func menuFalar() { atalho(HK_FALAR) }
    @objc func alternarEnviar() { ud.set(!enviarSozinho, forKey: "enviarSozinho"); montarMenu() }
    @objc func alternarAutoEnvio() {
        let ligar = !(segundosAutoEnvio > 0)
        ud.set(ligar, forKey: "autoSendSilencio")
        if !ligar { cancelarTimerSilencio() }
        montarMenu()
        log("envio automático após silêncio: \(ligar ? textoSegundos(segundosAutoEnvio) : "desligado")")
    }
    @objc func alternarContinuo() {
        let ligar = !modoContinuo
        ud.set(ligar, forKey: "continuousConversation")
        montarMenu()
        log("modo conversa contínua: \(ligar ? "ligado" : "desligado")")
        if !ligar && sessaoContinuaAtiva { encerrarSessaoContinua() }
    }
    @objc func escolherLeitura(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String, ModoLeitura(rawValue: s) != nil else { return }
        ud.set(s, forKey: "replyReadMode")
        ud.removeObject(forKey: "lerResposta")
        if s == ModoLeitura.off.rawValue { vigia?.invalidate(); vigiaAte = .distantPast }
        montarMenu()
        log("leitura da resposta: \(s)")
    }
    @objc func recarregar() {
        config = Config.load()
        hotkey = parseHotkey(config.hotkey) ?? parseHotkey("option+g")!
        registrar(HK_FALAR, hotkey.keyCode, hotkey.modifiers)
        ud.removeObject(forKey: "enviarSozinho"); ud.removeObject(forKey: "lerResposta"); ud.removeObject(forKey: "replyReadMode"); ud.removeObject(forKey: "autoSendSilencio"); ud.removeObject(forKey: "continuousConversation")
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
        if id == HK_ESC {
            if sessaoContinuaAtiva { encerrarSessaoContinua() } else { cancelar() }
            return
        }
        switch estado {
        case .parado:
            cancelarReabrir()
            if modoContinuo && !sessaoContinuaAtiva { sessaoContinuaAtiva = true; log("conversa contínua iniciada") }
            ouvir()
        case .falando:
            pararVoz()
            ouvir()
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
        ultimaTranscricao = ""
        cancelarTimerSilencio()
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
                if let res {
                    self.transcricao = res.bestTranscription.formattedString
                    if self.estado == .ouvindo { self.painel.corpo(self.transcricao); self.transcricaoMudou() }
                }
                if res?.isFinal == true || err != nil { let f = self.finalizou; self.finalizou = nil; f?() }
            }
        }
        estado = .ouvindo
        registrar(HK_ESC, UInt32(kVK_Escape), 0)
        item.button?.image = NSImage(systemSymbolName: "mic.circle.fill", accessibilityDescription: L("Ouvindo", "Listening"))
        painel.onCancel = { [weak self] in self?.cancelar() }
        let titulo = sessaoContinuaAtiva
            ? L("🎙️ Ouvindo… · Contínuo · Esc encerra", "🎙️ Listening… · Continuous · Esc ends")
            : L("🎙️ Ouvindo… fale o pedido", "🎙️ Listening… say your request")
        painel.mostrar(titulo, "", ok: L("Enviar  \(hotkey.label)", "Send  \(hotkey.label)"), cancel: sessaoContinuaAtiva ? L("Encerrar  esc", "End  esc") : L("Cancelar  esc", "Cancel  esc"))
        log("ouvindo (no aparelho: \(r.requiresOnDeviceRecognition))")
    }

    func pararAudio() {
        cancelarTimerSilencio()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        req?.endAudio()
    }

    func cancelar() {
        cancelarTimerSilencio()
        if sessaoContinuaAtiva { encerrarSessaoContinua(); return }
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
        if !sessaoContinuaAtiva { desregistrar(HK_ESC) }
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: appName)
        painel.esconder()
    }

    func parar(enviar: Bool) {
        guard estado == .ouvindo else { return }
        cancelarTimerSilencio()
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

    /// Decides whether the reply to this command is read, and for how long.
    /// Spoken modifier > route "speak" > menu/config mode.
    func leituraPara(_ cmd: Comando) -> ModoLeitura {
        let base = modoLeitura
        if cmd.fala == .muda { return .off }
        if cmd.fala == .alta { return base == .window ? .window : .nextOnly }
        if let s = cmd.rota?.speak {
            if !s { return .off }
            return base == .window ? .window : .nextOnly
        }
        return base
    }

    func copiar(_ t: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t, forType: .string)
    }

    func entregarTexto(_ t: String) {
        if sessaoContinuaAtiva && ehEncerrarConversa(t) { encerrarSessaoContinua(); return }
        guard !t.isEmpty else {
            estado = .parado; fim()
            if sessaoContinuaAtiva { agendarReabrir(0.5); return }
            avisar(L("Não ouvi nada. Aperte \(hotkey.label) e tente de novo.", "I didn't hear anything. Press \(hotkey.label) and try again.")); return
        }
        let cmd = analisarComando(t, routing: config.routing)
        let destino = cmd.rota.map { " → " + $0.name } ?? ""

        if cmd.rota != nil {
            // The previous conversation's watcher must never read messages of the new chat.
            pararVigia()
            esperaContinua?.invalidate(); esperaContinua = nil
        }
        if let rota = cmd.rota {
            painel.mostrar(L("⏳ Abrindo \(rota.name)…", "⏳ Opening \(rota.name)…"), cmd.mensagem, ok: nil, cancel: L("Cancelar  esc", "Cancel  esc"))
            if let erro = trocarChat(rota.busca, fallbackPID: alvoPID) {
                estado = .parado
                fim()
                if !cmd.mensagem.isEmpty { copiar(cmd.mensagem) }
                log("troca de chat falhou (\(erro))")
                if sessaoContinuaAtiva { agendarReabrir(4) }
                avisar(cmd.mensagem.isEmpty
                    ? L("Não consegui abrir \(rota.name): \(erro).", "Could not open \(rota.name): \(erro).")
                    : L("Não consegui abrir \(rota.name) (\(erro)). A mensagem ficou copiada: cole com ⌘V.", "Could not open \(rota.name) (\(erro)). The message was copied: paste with ⌘V."))
                return
            }
            log("chat aberto: \(rota.name)\(cmd.alvoDinamico ? " (nome falado, fora das rotas)" : "")")
            aguardarChatCarregar()   // no reading watcher here: only switching, nothing was sent
            trocouChatAgora = true
            if cmd.mensagem.isEmpty {
                estado = .parado
                fim()
                mostrarDestino(rota.name)
                if sessaoContinuaAtiva { agendarReabrir(0.8) }
                return
            }
        }
        let msg = cmd.mensagem
        guard !msg.isEmpty else {
            estado = .parado; fim()
            if sessaoContinuaAtiva { agendarReabrir(0.5); return }
            avisar(L("Não sobrou mensagem para enviar.", "There was no message left to send."))
            return
        }
        let leitura = leituraPara(cmd)
        // Everything already on screen (even if the chat was changed by hand or finished loading late) is old.
        vistos = []
        marcarVisiveisComoVistas()
        let aposTroca = trocouChatAgora
        trocouChatAgora = false
        let r = entregar(msg, enviar: enviarSozinho, fallbackPID: alvoPID)
        estado = .parado
        fim()
        switch r {
        case .enviado:
            log("enviado\(destino) (\(msg.count) caracteres), leitura: \(leitura.rawValue)")
            if leitura != .off { vigiar(apenasProxima: leitura == .nextOnly, enviado: enviarSozinho ? msg : nil, aposTroca: aposTroca) }
            if let rota = cmd.rota { mostrarDestino(rota.name) }   // a reply being read replaces it with the reading panel
            if sessaoContinuaAtiva {
                if leitura != .off { esperarLeituraContinua() } else { esperarRespostaSilenciosa() }
            }
        case .noCampo(let por):
            log("no campo\(destino) (\(por)) (\(msg.count) caracteres)")
            if enviarSozinho { avisar(L("Deixei o texto no campo\(destino), sem enviar: \(por). Confira e aperte Enter.", "I left the text in the field\(destino), not sent: \(por). Check it and press Return.")) }
            else if let rota = cmd.rota { mostrarDestino(rota.name) }
        case .falhou(let por):
            if sessaoContinuaAtiva { agendarReabrir(4) }
            copiar(msg)
            avisar(L("Não pus o texto no app\(destino) (\(por)). Ele ficou copiado: cole com ⌘V.", "Could not put the text in the app\(destino) (\(por)). It was copied: paste with ⌘V."))
        }
    }

    /// Stops watching for replies (e.g. before switching chat), so an old watcher never reads the new chat.
    func pararVigia() {
        vigia?.invalidate(); vigia = nil
        vigiaAte = .distantPast
        pendente = [:]
    }

    /// Marks every message currently visible as already seen.
    func marcarVisiveisComoVistas() {
        for m in mensagens(fallbackPID: alvoPID) { vistos.insert(m.chave) }
        pendente = [:]
    }

    /// After switching chat: waits until the new chat's message list stops changing (at least ~0.6 s, up to ~3 s),
    /// then marks everything visible as seen.
    func aguardarChatCarregar() {
        ms(600)
        var anterior = -1
        var estavel = 0
        for _ in 0..<12 {
            let n = mensagens(fallbackPID: alvoPID).count
            if n == anterior && n > 0 { estavel += 1; if estavel >= 2 { break } } else { estavel = 0 }
            anterior = n
            ms(200)
        }
        marcarVisiveisComoVistas()
    }

    /// Short visual confirmation of the chat that was opened, e.g. "→ Chefe".
    func mostrarDestino(_ nome: String) {
        painel.mostrar("→ \(nome)", "", ok: nil, cancel: L("Fechar", "Close"))
        painel.onCancel = { [weak self] in self?.painel.esconder(); self?.painel.onCancel = { self?.cancelar() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.estado == .parado { self?.painel.esconder() }
        }
    }

    // Reads new bot replies aloud: only the next one (apenasProxima), or any new one for up to 10 minutes after sending.
    /// `enviado`: text of the message just sent. Bot messages that appear BEFORE the user's sent message
    /// (old history that finished loading late) are marked seen and never read.
    /// `aposTroca`: the chat was just switched. Until the sent message shows up as a user message,
    /// anything that appears is treated as old history still loading, and marked seen.
    func vigiar(apenasProxima: Bool, enviado: String? = nil, aposTroca: Bool = false) {
        var esperandoEnviada = aposTroca && enviarSozinho
        let textoEnviado = enviado.map { clean($0) } ?? ""
        vigiaAte = Date().addingTimeInterval(600)
        pendente = [:]
        vigia?.invalidate()
        vigia = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard let self else { return }
            if Date() > self.vigiaAte { t.invalidate(); return }
            if self.estado == .ouvindo || self.estado == .finalizando { return }
            var lista = mensagens(fallbackPID: self.alvoPID)
            if !textoEnviado.isEmpty {
                let casa: (Msg) -> Bool = { m in
                    guard !ehDoBot(m) else { return false }
                    let t = clean(m.texto)
                    return !t.isEmpty && (t == textoEnviado || t.hasPrefix(textoEnviado) || textoEnviado.hasPrefix(t))
                }
                if let i = lista.lastIndex(where: casa) {
                    for m in lista[..<i] where !self.vistos.contains(m.chave) { self.vistos.insert(m.chave); self.pendente[m.chave] = nil }
                    lista = Array(lista[i...])
                    esperandoEnviada = false
                } else if esperandoEnviada {
                    for m in lista where !self.vistos.contains(m.chave) { self.vistos.insert(m.chave) }
                    self.pendente = [:]
                    return
                }
            }
            for m in lista where !self.vistos.contains(m.chave) {
                if !ehDoBot(m) { self.vistos.insert(m.chave); continue }
                if self.pendente[m.chave] == m.texto {   // text stopped changing
                    self.vistos.insert(m.chave); self.pendente[m.chave] = nil
                    self.falar(m.texto)
                    if apenasProxima { self.vigiaAte = .distantPast; t.invalidate(); return }
                } else { self.pendente[m.chave] = m.texto }
            }
        }
    }

    func falar(_ s: String) {
        let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: config.locale)
        voz.speak(u)
        falasNaFila += 1
        inicioFala = Date()
        lendoNestaRodada = true
        if estado == .parado {
            estado = .falando
            registrar(HK_ESC, UInt32(kVK_Escape), 0)
            painel.onCancel = { [weak self] in self?.cancelar() }
            painel.mostrar(L("🔊 Lendo a resposta", "🔊 Reading the reply"), s, ok: nil, cancel: L("Parar  esc", "Stop  esc"))
        }
        log("lendo resposta (\(s.count) caracteres)")
    }

    func pararVoz() { falasNaFila = 0; voz.stopSpeaking(at: .immediate); estado = .parado; fim() }

    /// Called on the main queue when the speech queue becomes empty.
    func leituraTerminou(_ motivo: String) {
        guard estado == .falando else { return }
        falasNaFila = 0
        log(motivo)
        estado = .parado
        fim()
        if sessaoContinuaAtiva && esperaContinua != nil {
            esperaContinua?.invalidate(); esperaContinua = nil
            agendarReabrir(0.6)
        }
    }
}

extension App: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.falasNaFila = max(0, self.falasNaFila - 1)
            guard self.falasNaFila == 0 else { return }
            // isSpeaking can still be true inside didFinish on recent macOS, so don't check it here.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if self.falasNaFila == 0 { self.leituraTerminou("leitura concluída") }
            }
        }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        DispatchQueue.main.async { self.falasNaFila = 0 }
    }
}

// MARK: Command-line test modes

let args = CommandLine.arguments

// Shows how a spoken text would be interpreted (routing and reply modifiers). Does not touch any app.
func analisarCLI(_ t: String) {
    let c = analisarComando(t, routing: config.routing)
    let fala = c.fala == nil ? "-" : (c.fala == .muda ? "sem voz" : "com voz")
    print("roteamento=\(config.routing.enabled ? "ligado" : "desligado")")
    print("destino=\(c.rota?.name ?? "-")")
    print("busca=\(c.rota?.busca ?? "-")")
    print("dinamico=\(c.alvoDinamico)")
    print("so_trocar=\(c.soTrocar)")
    print("fala=\(fala)")
    print("mensagem=\(c.mensagem)")
    print("encerrar_conversa=\(ehEncerrarConversa(t))")
}
if args.count >= 2 && (args[1] == "--help" || args[1] == "-h" || args[1] == "--version") {
    print("\(appName) \(appVersion)")
    print("usage: SkybridgeVoice [--transcrever file.aiff] [--entregar \"text\" [--enviar] [--limpar]] [--mensagens] [--analisar \"spoken text\"]")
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
} else if args.count >= 3 && args[1] == "--analisar" {
    analisarCLI(args[2])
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

