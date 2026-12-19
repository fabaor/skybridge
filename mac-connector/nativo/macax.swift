// macax - leitor/atuador de Acessibilidade do macOS para o mac-conector.
// Compilar: swiftc -O -swift-version 5 macax.swift -o macax
import Foundation
import AppKit
import ApplicationServices
import Vision

typealias Json = [String: Any]
struct MErr: Error, CustomStringConvertible { let description: String; init(_ m: String) { description = m } }

func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
func r1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

func str(_ j: Json, _ k: String) -> String? {
    if let s = j[k] as? String { return s }
    if let n = j[k] as? NSNumber { return n.stringValue }
    return nil
}
func int(_ j: Json, _ k: String) -> Int? { (j[k] as? NSNumber)?.intValue ?? Int(j[k] as? String ?? "") }
func dbl(_ j: Json, _ k: String) -> Double? { (j[k] as? NSNumber)?.doubleValue }
func bool(_ j: Json, _ k: String, _ d: Bool) -> Bool { (j[k] as? Bool) ?? d }

// MARK: AX basico
func axErr(_ e: AXError) -> String {
    switch e {
    case .success: return "ok"
    case .cannotComplete: return "cannotComplete (app ocupado ou nao responde)"
    case .actionUnsupported: return "actionUnsupported"
    case .attributeUnsupported: return "attributeUnsupported"
    case .apiDisabled: return "apiDisabled (falta permissao de Acessibilidade)"
    case .notImplemented: return "notImplemented (o app nao expoe Acessibilidade)"
    case .noValue: return "noValue"
    case .invalidUIElement: return "invalidUIElement (elemento sumiu)"
    default: return "AXError \(e.rawValue)"
    }
}
func axAttr(_ el: AXUIElement, _ n: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, n as CFString, &v) == .success ? v : nil
}
func asAX(_ v: CFTypeRef?) -> AXUIElement? {
    guard let v = v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}
func axChildren(_ el: AXUIElement) -> [AXUIElement] { (axAttr(el, "AXChildren") as? [AXUIElement]) ?? [] }
func axWindows(_ app: AXUIElement) -> [AXUIElement] {
    var wins = (axAttr(app, "AXWindows") as? [AXUIElement]) ?? []
    if !wins.isEmpty { return wins }
    for attr in ["AXFocusedWindow", "AXMainWindow"] {
        if let w = asAX(axAttr(app, attr)), !wins.contains(where: { CFEqual($0, w) }) { wins.append(w) }
    }
    if !wins.isEmpty { return wins }
    for c in axChildren(app) where axString(c, "AXRole") == "AXWindow" {
        wins.append(c)
    }
    return wins
}
func axString(_ el: AXUIElement, _ n: String) -> String? { axAttr(el, n) as? String }

func axFrame(_ el: AXUIElement) -> CGRect? {
    guard let pv = axAttr(el, "AXPosition"), let sv = axAttr(el, "AXSize"),
          CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    guard AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
}
func frameArr(_ r: CGRect) -> [Int] { [Int(r.origin.x.rounded()), Int(r.origin.y.rounded()), Int(r.size.width.rounded()), Int(r.size.height.rounded())] }

let infoAttrs = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXValue", "AXHelp", "AXIdentifier", "AXEnabled", "AXPosition", "AXSize", "AXSelected"] as CFArray

func cleanAX(_ x: Any) -> AnyObject? {
    let o = x as AnyObject
    if o is NSNull { return nil }
    if CFGetTypeID(o) == AXValueGetTypeID(), AXValueGetType(o as! AXValue) == .axError { return nil }
    return o
}

func info(_ el: AXUIElement) -> Json {
    var out: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(el, infoAttrs, AXCopyMultipleAttributeOptions(rawValue: 0), &out) == .success,
          let arr = out as? [Any], arr.count == 11 else { return [:] }
    var j = Json()
    func s(_ i: Int) -> String? { if let v = cleanAX(arr[i]) as? String, !v.isEmpty { return v }; return nil }
    if let v = s(0) { j["role"] = v }
    if let v = s(1) { j["subrole"] = v }
    if let v = s(2) { j["title"] = v }
    if let v = s(3) { j["desc"] = v }
    if let o = cleanAX(arr[4]) {
        if let v = o as? String, !v.isEmpty { j["value"] = String(v.prefix(300)) }
        else if CFGetTypeID(o) != AXValueGetTypeID(), let n = o as? NSNumber { j["value"] = n.stringValue }
    }
    if let v = s(5) { j["help"] = v }
    if let v = s(6) { j["id"] = v }
    if let v = cleanAX(arr[7]) as? Bool { j["enabled"] = v }
    if let v = cleanAX(arr[10]) as? Bool, v { j["selected"] = true }
    if let pv = cleanAX(arr[8]), let sv = cleanAX(arr[9]),
       CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() {
        var p = CGPoint.zero, sz = CGSize.zero
        if AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &sz) {
            j["frame"] = frameArr(CGRect(origin: p, size: sz))
        }
    }
    return j
}

// MARK: apps
func appNames(_ a: NSRunningApplication) -> [String] {
    [a.localizedName, a.bundleIdentifier, a.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0 }
}
func findRunning(_ q: String?) -> NSRunningApplication? {
    guard let q = q, !q.isEmpty else { return NSWorkspace.shared.frontmostApplication }
    if let pid = Int32(q), let a = NSRunningApplication(processIdentifier: pid) { return a }
    let fq = fold(q)
    let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
    if let a = apps.first(where: { appNames($0).contains { fold($0) == fq } }) { return a }
    return apps.first { appNames($0).contains { fold($0).contains(fq) } }
}
func findApp(_ q: String?) throws -> NSRunningApplication {
    if let a = findRunning(q) { return a }
    throw MErr(q == nil ? "nenhum app na frente" : "app nao esta aberto: \(q!) (use open_app)")
}
func appURL(_ q: String) throws -> URL {
    if q.contains("."), !q.contains(" "), let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: q) { return u }
    let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", "/System/Library/CoreServices", NSHomeDirectory() + "/Applications"]
    var cands: [(String, String)] = []
    for d in dirs {
        for f in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") {
            let p = d + "/" + f
            cands.append((p, fold(String(f.dropLast(4)))))
            cands.append((p, fold(FileManager.default.displayName(atPath: p))))
        }
    }
    let fq = fold(q)
    if let c = cands.first(where: { $0.1 == fq }) ?? cands.first(where: { $0.1.contains(fq) }) { return URL(fileURLWithPath: c.0) }
    throw MErr("nao achei o app: \(q)")
}
func appJson(_ a: NSRunningApplication) -> Json {
    ["name": a.localizedName ?? "", "bundleId": a.bundleIdentifier ?? "", "pid": Int(a.processIdentifier),
     "active": a.isActive, "hidden": a.isHidden]
}

struct Ctx { let run: NSRunningApplication; let ax: AXUIElement }
func ctx(_ j: Json) throws -> Ctx {
    guard AXIsProcessTrusted() else { throw MErr("sem permissao de Acessibilidade para este processo (rode a acao status)") }
    let a = try findApp(str(j, "app"))
    let ax = AXUIElementCreateApplication(a.processIdentifier)
    if bool(j, "autoAx", true) && isElectron(a) { _ = enableAX(ax) }
    return Ctx(run: a, ax: ax)
}

// Apps Electron so expoem a arvore de acessibilidade completa com AXManualAccessibility ligado.
func isElectron(_ a: NSRunningApplication) -> Bool {
    guard let u = a.bundleURL else { return false }
    return FileManager.default.fileExists(atPath: u.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
}
// Devolve true se precisou ligar agora (espera o app montar a arvore).
// O Electron nao devolve o valor na leitura, entao marcamos por pid em /tmp para so esperar na primeira vez.
func enableAX(_ ax: AXUIElement) -> Bool {
    var pid: pid_t = 0
    AXUIElementGetPid(ax, &pid)
    let mark = NSTemporaryDirectory() + "macax-ax-\(pid)"
    AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    if FileManager.default.fileExists(atPath: mark) { return false }
    FileManager.default.createFile(atPath: mark, contents: nil)
    usleep(600_000)
    return true
}
func aEnableAx(_ j: Json) throws -> Any {
    guard AXIsProcessTrusted() else { throw MErr("sem permissao de Acessibilidade para este processo (rode a acao status)") }
    let a = try findApp(str(j, "app"))
    let ax = AXUIElementCreateApplication(a.processIdentifier)
    let changed = enableAX(ax)
    return ["app": appJson(a), "electron": isElectron(a), "firstTime": changed] as Json
}

func pickWindow(_ j: Json, _ c: Ctx) throws -> (Int, AXUIElement) {
    let wins = axWindows(c.ax)
    guard !wins.isEmpty else { throw MErr("\(c.run.localizedName ?? "app") nao tem janela") }
    if let sel = j["window"] {
        if let n = (sel as? NSNumber)?.intValue, !(sel is String) {
            guard n >= 0 && n < wins.count else { throw MErr("janela \(n) nao existe (ha \(wins.count))") }
            return (n, wins[n])
        }
        if let s = sel as? String {
            if let n = Int(s), n >= 0, n < wins.count { return (n, wins[n]) }
            let fs = fold(s)
            if let i = wins.firstIndex(where: { fold(axString($0, "AXTitle") ?? "").contains(fs) }) { return (i, wins[i]) }
            throw MErr("nenhuma janela com titulo contendo: \(s)")
        }
    }
    for attr in ["AXFocusedWindow", "AXMainWindow"] {
        if let f = asAX(axAttr(c.ax, attr)), let i = wins.firstIndex(where: { CFEqual($0, f) }) { return (i, wins[i]) }
    }
    return (0, wins[0])
}

func elementAt(_ app: AXUIElement, _ path: String) -> AXUIElement? {
    let segs = path.split(separator: "/").map(String.init)
    guard let first = segs.first else { return nil }
    var cur: AXUIElement
    if first == "a" { cur = app }
    else if first == "m" { guard let m = asAX(axAttr(app, "AXMenuBar")) else { return nil }; cur = m }
    else if first.hasPrefix("w"), let n = Int(first.dropFirst()) {
        let w = axWindows(app); guard n >= 0 && n < w.count else { return nil }; cur = w[n]
    } else { return nil }
    for s in segs.dropFirst() {
        guard let i = Int(s) else { return nil }
        let k = axChildren(cur); guard i >= 0 && i < k.count else { return nil }
        cur = k[i]
    }
    return cur
}

func rootFor(_ j: Json, _ c: Ctx) throws -> (AXUIElement, String) {
    if let p = str(j, "path") {
        guard let e = elementAt(c.ax, p) else { throw MErr("caminho nao encontrado: \(p) (a tela mudou?)") }
        return (e, p)
    }
    if str(j, "scope") == "app" { return (c.ax, "a") }
    let (i, w) = try pickWindow(j, c)
    return (w, "w\(i)")
}

// MARK: busca
final class Walker {
    var visited = 0
    var truncated = false
    let maxNodes: Int
    let deadline: Double
    init(maxNodes: Int, timeoutMs: Double) { self.maxNodes = maxNodes; deadline = nowMs() + timeoutMs }
    func walk(_ el: AXUIElement, _ path: String, _ depth: Int, _ maxDepth: Int, _ f: (AXUIElement, String, Int, Json) -> Bool) -> Bool {
        if visited >= maxNodes || nowMs() > deadline { truncated = true; return false }
        visited += 1
        if !f(el, path, depth, info(el)) { return false }
        if depth >= maxDepth { return true }
        for (i, k) in axChildren(el).enumerated() {
            if !walk(k, path + "/" + String(i), depth + 1, maxDepth, f) { return false }
        }
        return true
    }
}

func normRole(_ s: String) -> String { (s.hasPrefix("AX") ? s : "AX" + s).lowercased() }
struct Query {
    var role: String?, subrole: String?, text: String?, exact = false
    var any: Bool { role != nil || subrole != nil || text != nil }
}
func query(_ j: Json) -> Query {
    Query(role: str(j, "role"), subrole: str(j, "subrole"), text: str(j, "title") ?? str(j, "text"), exact: bool(j, "exact", false))
}
func matches(_ q: Query, _ i: Json) -> Bool {
    if let r = q.role, normRole(r) != (i["role"] as? String ?? "").lowercased() { return false }
    if let r = q.subrole, normRole(r) != (i["subrole"] as? String ?? "").lowercased() { return false }
    if let t = q.text {
        let ft = fold(t)
        let fields = ["title", "desc", "value", "id", "help"].compactMap { i[$0] as? String }.map(fold)
        if !fields.contains(where: { q.exact ? $0 == ft : $0.contains(ft) }) { return false }
    }
    return true
}

struct Hit { let el: AXUIElement; let path: String; let inf: Json }
func hitJson(_ h: Hit) -> Json { var j = h.inf; j["path"] = h.path; return j }

func search(_ j: Json, limit: Int) throws -> (c: Ctx, hits: [Hit], truncated: Bool) {
    let c = try ctx(j)
    let q = query(j)
    let (root, rp) = try rootFor(j, c)
    var hits: [Hit] = []
    let w = Walker(maxNodes: int(j, "maxNodes") ?? 6000, timeoutMs: dbl(j, "searchMs") ?? 8000)
    if !q.any {
        guard str(j, "path") != nil else { throw MErr("informe role, title ou path") }
        return (c, [Hit(el: root, path: rp, inf: info(root))], false)
    }
    _ = w.walk(root, rp, 0, int(j, "depth") ?? 20) { el, p, _, inf in
        if matches(q, inf) { hits.append(Hit(el: el, path: p, inf: inf)); if hits.count >= limit { return false } }
        return true
    }
    return (c, hits, w.truncated && hits.count < limit)
}

func pickHit(_ j: Json) throws -> (Ctx, Hit) {
    let idx = int(j, "index") ?? 0
    let r = try search(j, limit: idx + 1)
    guard idx < r.hits.count else {
        throw MErr("elemento nao encontrado" + (r.truncated ? " (busca cortada por limite; tente depth/maxNodes)" : ""))
    }
    return (r.c, r.hits[idx])
}

// MARK: acoes
func aApps(_ j: Json) throws -> Any {
    let all = bool(j, "all", false)
    return NSWorkspace.shared.runningApplications.filter { all ? $0.activationPolicy != .prohibited : $0.activationPolicy == .regular }.map(appJson)
}

func aStatus(_ j: Json) throws -> Any {
    ["axTrusted": AXIsProcessTrusted(), "screenRecording": CGPreflightScreenCaptureAccess(),
     "macos": ProcessInfo.processInfo.operatingSystemVersionString, "version": "0.2.1"]
}

func aOpenApp(_ j: Json) throws -> Any {
    guard let q = str(j, "app") ?? str(j, "name") ?? str(j, "bundle") else { throw MErr("falta app") }
    let t0 = nowMs()
    let timeout = dbl(j, "timeoutMs") ?? 10000
    let before = findRunning(q)
    let wasRunning = before != nil && str(j, "app") != nil || before != nil
    let url: URL
    if let u = before?.bundleURL { url = u } else { url = try appURL(q) }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = bool(j, "activate", true)
    let sem = DispatchSemaphore(value: 0)
    var opened: NSRunningApplication?
    var oerr: Error?
    NSWorkspace.shared.openApplication(at: url, configuration: cfg) { a, e in opened = a; oerr = e; sem.signal() }
    if sem.wait(timeout: .now() + timeout / 1000) == .timedOut { throw MErr("timeout abrindo \(q)") }
    if let e = oerr { throw MErr("falha ao abrir \(q): \(e.localizedDescription)") }
    guard let app = opened ?? findRunning(q) else { throw MErr("app nao apareceu: \(q)") }
    if bool(j, "activate", true) {
        app.activate(options: [.activateIgnoringOtherApps])
    }
    var wins = 0
    if bool(j, "wait", true) {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        var nudged = false
        while true {
            wins = axWindows(ax).count
            if wins > 0 { break }
            if !nudged && nowMs() - t0 > 700 {
                nudged = true
                if let bid = app.bundleIdentifier {
                    let osa = Process()
                    osa.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                    osa.arguments = ["-e", "tell application id \"\(bid)\" to reopen", "-e", "tell application id \"\(bid)\" to activate"]
                    try? osa.run()
                    osa.waitUntilExit()
                }
                app.activate(options: [.activateIgnoringOtherApps])
            }
            if nowMs() - t0 > timeout { throw MErr("\(app.localizedName ?? q) abriu mas nenhuma janela apareceu em \(Int(timeout)) ms (launched=\(!wasRunning))") }
            usleep(40_000)
        }
        if bool(j, "activate", true) {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }
    var d = appJson(app)
    d["launched"] = !wasRunning
    d["windows"] = wins
    return d
}

func winJson(_ w: AXUIElement, _ i: Int) -> Json {
    var j: Json = ["path": "w\(i)"]
    if let t = axString(w, "AXTitle") { j["title"] = t }
    if let f = axFrame(w) { j["frame"] = frameArr(f) }
    if let m = axAttr(w, "AXMain") as? Bool { j["main"] = m }
    if let m = axAttr(w, "AXMinimized") as? Bool, m { j["minimized"] = true }
    if let s = axString(w, "AXSubrole") { j["subrole"] = s }
    return j
}
func aWindows(_ j: Json) throws -> Any {
    guard AXIsProcessTrusted() else { throw MErr("sem permissao de Acessibilidade") }
    let apps: [NSRunningApplication] = str(j, "app") != nil ? [try findApp(str(j, "app"))]
        : NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    var out: [Json] = []
    for a in apps {
        let ax = AXUIElementCreateApplication(a.processIdentifier)
        for (i, w) in axWindows(ax).enumerated() {
            var wj = winJson(w, i)
            wj["app"] = a.localizedName ?? ""
            out.append(wj)
        }
    }
    return out
}

func aTree(_ j: Json) throws -> Any {
    let c = try ctx(j)
    let (root, rp) = try rootFor(j, c)
    let compact = bool(j, "compact", true)
    let w = Walker(maxNodes: int(j, "maxNodes") ?? 400, timeoutMs: dbl(j, "searchMs") ?? 8000)
    var nodes: [Json] = []
    _ = w.walk(root, rp, 0, int(j, "depth") ?? 6) { _, p, d, inf in
        let hasText = inf["title"] != nil || inf["desc"] != nil || inf["value"] != nil || inf["id"] != nil
        let boring = ["AXGroup", "AXUnknown", "AXSplitGroup", "AXScrollArea"].contains(inf["role"] as? String ?? "AXUnknown")
        if compact && boring && !hasText && d > 0 { return true }
        var n = inf; n["path"] = p; n["depth"] = d
        nodes.append(n)
        return true
    }
    return ["app": c.run.localizedName ?? "", "root": rp, "count": nodes.count, "truncated": w.truncated, "nodes": nodes] as Json
}

func aFind(_ j: Json) throws -> Any {
    guard query(j).any else { throw MErr("informe role e/ou title") }
    let r = try search(j, limit: int(j, "limit") ?? 50)
    return ["count": r.hits.count, "truncated": r.truncated, "items": r.hits.map(hitJson)] as Json
}

func aWaitFor(_ j: Json) throws -> Any {
    guard query(j).any || str(j, "path") != nil else { throw MErr("informe role, title ou path") }
    let t0 = nowMs()
    let timeout = dbl(j, "timeoutMs") ?? 5000
    let gone = bool(j, "gone", false)
    var last = "nao apareceu"
    while true {
        do {
            let r = try search(j, limit: 1)
            if gone { if r.hits.isEmpty { return ["gone": true, "waitedMs": r1(nowMs() - t0)] as Json } }
            else if let h = r.hits.first { var d = hitJson(h); d["waitedMs"] = r1(nowMs() - t0); return d }
        } catch let e as MErr { if gone { return ["gone": true, "waitedMs": r1(nowMs() - t0)] as Json }; last = e.description }
        if nowMs() - t0 > timeout { throw MErr("timeout \(Int(timeout)) ms: \(gone ? "elemento ainda existe" : last)") }
        usleep(40_000)
    }
}

func aPress(_ j: Json) throws -> Any {
    let (c, hit) = try pickHit(j)
    var path = hit.path
    var el = hit.el
    for _ in 0...4 {
        var acts: CFArray?
        AXUIElementCopyActionNames(el, &acts)
        let names = (acts as? [String]) ?? []
        var sel = DarwinBoolean(false)
        let canSelect = AXUIElementIsAttributeSettable(el, "AXSelected" as CFString, &sel) == .success && sel.boolValue
        let method = names.contains("AXPress") ? "AXPress" : (canSelect ? "select" : nil)
        if let m = method {
            var d = info(el); d["path"] = path; d["method"] = m
            if bool(j, "dry", false) { d["dry"] = true; return d }
            let e = m == "AXPress" ? AXUIElementPerformAction(el, "AXPress" as CFString)
                : AXUIElementSetAttributeValue(el, "AXSelected" as CFString, kCFBooleanTrue)
            if e != .success { throw MErr("\(m) falhou em \(path): \(axErr(e))") }
            return d
        }
        var segs = path.split(separator: "/").map(String.init)
        if segs.count <= 1 { break }
        segs.removeLast()
        path = segs.joined(separator: "/")
        guard let up = elementAt(c.ax, path) else { break }
        el = up
    }
    throw MErr("elemento achado em \(hit.path) mas nem ele nem seus pais aceitam AXPress/selecao; use click_at com o frame \(hit.inf["frame"] ?? "?")")
}

func aFocus(_ j: Json) throws -> Any {
    let c = try ctx(j)
    if query(j).any || str(j, "path") != nil {
        let (_, hit) = try pickHit(j)
        let e = AXUIElementSetAttributeValue(hit.el, "AXFocused" as CFString, kCFBooleanTrue)
        if e != .success { throw MErr("AXFocused falhou: \(axErr(e))") }
        return hitJson(hit)
    }
    AXUIElementSetAttributeValue(c.ax, "AXFrontmost" as CFString, kCFBooleanTrue)
    var d = appJson(c.run)
    if let (i, w) = try? pickWindow(j, c) {
        AXUIElementPerformAction(w, "AXRaise" as CFString)
        d["window"] = winJson(w, i)
    }
    return d
}

func post(_ ev: CGEvent?, _ pid: pid_t?) {
    guard let ev = ev else { return }
    if let p = pid { ev.postToPid(p) } else { ev.post(tap: .cghidEventTap) }
}

// Teclado: postToPid NAO chega aos paineis Abrir/Salvar (processo XPC openAndSavePanelService).
// Se o app alvo esta na frente (frontGuard garante isso quando "app" e passado), envia pelo HID,
// que entrega ao campo realmente focado, inclusive dentro do painel.
func postKeyboard(_ ev: CGEvent?, _ pid: pid_t?) {
    guard let ev = ev else { return }
    if let p = pid, NSWorkspace.shared.frontmostApplication?.processIdentifier != p {
        ev.postToPid(p)
    } else {
        ev.post(tap: .cghidEventTap)
    }
}

func pressComboHID(_ code: CGKeyCode, _ flags: CGEventFlags) {
    for down in [true, false] {
        let ev = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        ev?.flags = flags
        ev?.post(tap: .cghidEventTap)
    }
}

// Cola texto com Cmd+V pelo HID e restaura o clipboard anterior (todos os tipos).
func pasteTextHID(_ text: String) {
    let pb = NSPasteboard.general
    var saved: [[NSPasteboard.PasteboardType: Data]] = []
    for item in pb.pasteboardItems ?? [] {
        var d: [NSPasteboard.PasteboardType: Data] = [:]
        for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
        saved.append(d)
    }
    pb.clearContents()
    pb.setString(text, forType: .string)
    usleep(80_000)
    pressComboHID(9, .maskCommand)
    usleep(450_000)
    pb.clearContents()
    if !saved.isEmpty {
        let items = saved.map { d -> NSPasteboardItem in
            let it = NSPasteboardItem()
            for (t, data) in d { it.setData(data, forType: t) }
            return it
        }
        pb.writeObjects(items)
    }
}

func isSettable(_ el: AXUIElement, _ attr: String) -> Bool {
    var b = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(el, attr as CFString, &b) == .success && b.boolValue
}

// Procura um campo de texto editavel dentro do dialogo/painel aberto (ex.: busca do painel Abrir).
func editableFieldIn(_ root: AXUIElement) -> AXUIElement? {
    let walker = Walker(maxNodes: 3000, timeoutMs: 3000)
    var found: AXUIElement? = nil
    _ = walker.walk(root, "m", 0, 25) { el, _, _, inf in
        let role = inf["role"] as? String ?? ""
        if (role == "AXTextField" || role == "AXComboBox"), (inf["enabled"] as? Bool) != false, isSettable(el, "AXValue") {
            found = el
            return false
        }
        return true
    }
    return found
}
func targetPid(_ j: Json) throws -> pid_t? {
    guard AXIsProcessTrusted() else { throw MErr("sem permissao de Acessibilidade") }
    return str(j, "app") == nil ? nil : try findApp(str(j, "app")).processIdentifier
}


// MARK: guardas de foco e verificacao (0.2.1)
func hasSheet(_ w: AXUIElement) -> Bool { axChildren(w).contains { axString($0, "AXRole") == "AXSheet" } }

// Dialogo/folha modal que bloqueia o app alvo (nil se nao achou). Com folha aberta, o AXFocusedWindow do app
// e a propria AXSheet (visto no Editor de Texto, macOS 27), e a janela dona tem a AXSheet como filha.
func dialogOver(_ ax: AXUIElement, _ tw: AXUIElement?) -> String? {
    if let fw = asAX(axAttr(ax, "AXFocusedWindow")) {
        let t = axString(fw, "AXTitle") ?? ""
        let sub = axString(fw, "AXSubrole") ?? ""
        if axString(fw, "AXRole") == "AXSheet" { return "folha (sheet) \"\(axString(fw, "AXIdentifier") ?? t)\"" }
        if (axAttr(fw, "AXModal") as? Bool) == true { return "janela modal \"\(t)\"" }
        if sub == "AXDialog" || sub == "AXSystemDialog" { return "\(sub) \"\(t)\"" }
        if hasSheet(fw) { return "folha (sheet) em \"\(t)\"" }
    }
    if let w = tw, hasSheet(w) { return "folha (sheet) em \"\(axString(w, "AXTitle") ?? "")\"" }
    return nil
}

// Janelas normais de OUTROS apps que cobrem o frame dado (da mais alta para a mais baixa), via CGWindowList
// (nao precisa de Gravacao de Tela). Para na primeira janela do proprio app alvo.
func coveringWindows(over frame: CGRect, target: pid_t) -> [(pid: pid_t, name: String, rect: CGRect)] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
    var out: [(pid: pid_t, name: String, rect: CGRect)] = []
    for w in list {
        guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
              let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              let pid = w[kCGWindowOwnerPID as String] as? Int32 else { continue }
        let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
        if r.width < 40 || r.height < 40 { continue }
        let inter = r.intersection(frame)
        if inter.isNull || inter.width * inter.height < frame.width * frame.height * 0.2 { continue }
        if pid == target { break }
        out.append((pid, (w[kCGWindowOwnerName as String] as? String) ?? "?", r))
    }
    return out
}

// Minimiza (AXMinimized) a janela de outro app com esse frame. Nunca fecha nem clica. Devolve o titulo, ou nil se nao deu.
func minimizeWindow(pid: pid_t, rect: CGRect) -> String? {
    for w in axWindows(AXUIElementCreateApplication(pid)) {
        guard let f = axFrame(w), abs(f.origin.x - rect.origin.x) < 3, abs(f.origin.y - rect.origin.y) < 3,
              abs(f.width - rect.width) < 3, abs(f.height - rect.height) < 3 else { continue }
        if AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanTrue) == .success { return axString(w, "AXTitle") ?? "" }
    }
    return nil
}

func axIsFront(_ ax: AXUIElement) -> Bool { (axAttr(ax, "AXFrontmost") as? Bool) == true }
func pump(_ s: Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow: s)) }

// Antes de type/key: so roda quando "app" vem no pedido (checkFocus:false desliga).
// Se outro app esta na frente ou uma janela de outro app cobre a janela alvo, MINIMIZA essas janelas (nunca fecha,
// nunca clica) e traz o app alvo para a frente. Dialogo/folha modal do proprio app nao da para minimizar: nao fecha
// nada, so tenta trazer a janela alvo e, se ainda bloquear, falha explicando. Devolve o que foi feito.
func frontGuard(_ j: Json) throws -> [String] {
    guard let q = str(j, "app"), bool(j, "checkFocus", true) else { return [] }
    let target = try findApp(q)
    let tn = target.localizedName ?? q
    let tpid = target.processIdentifier
    let ax = AXUIElementCreateApplication(tpid)
    let allowDialog = bool(j, "allowDialog", false)
    var notes: [String] = []

    let fw0 = asAX(axAttr(ax, "AXFocusedWindow"))
    var tw = fw0
    if let want = str(j, "expectWindow") {
        guard let w = axWindows(ax).first(where: { fold(axString($0, "AXTitle") ?? "").contains(fold(want)) }) else {
            throw MErr("nao ha janela \"\(want)\" em \(tn) (em foco: \"\(fw0.flatMap { axString($0, "AXTitle") } ?? "")\"). Nada foi enviado")
        }
        tw = w
    } else if !allowDialog, let f = fw0, let mw = asAX(axAttr(ax, "AXMainWindow")), !CFEqual(mw, f) {
        tw = mw
    }
    var needRaise = tw != nil && (fw0 == nil || !CFEqual(tw!, fw0!))

    for _ in 0..<4 {
        let blockers = tw.flatMap { axFrame($0) }.map { coveringWindows(over: $0, target: tpid) } ?? []
        if blockers.isEmpty && axIsFront(ax) && !needRaise { break }
        var stuck: [String] = []
        for b in blockers {
            if let t = minimizeWindow(pid: b.pid, rect: b.rect) {
                let n = "minimizei a janela \"\(t)\" de \(b.name)"
                if !notes.contains(n) { notes.append(n) }
            } else { stuck.append("\(b.name) (\(frameArr(b.rect)))") }
        }
        if !stuck.isEmpty {
            throw MErr("a janela de \(stuck.joined(separator: ", ")) cobre \(tn) e nao da para minimizar (sem botao de minimizar, ex.: dialogo do sistema). Nao fechei nem cliquei em nada. Nada foi enviado\(notes.isEmpty ? "" : ". Feito antes: " + notes.joined(separator: "; "))")
        }
        if target.isHidden { target.unhide(); notes.append("reexibi \(tn)") }
        AXUIElementSetAttributeValue(ax, "AXFrontmost" as CFString, kCFBooleanTrue)
        if let w = tw { AXUIElementPerformAction(w, "AXRaise" as CFString) }
        needRaise = false
        let t0 = nowMs()
        while nowMs() - t0 < 1200 {
            pump(0.05)
            let cov = tw.flatMap { axFrame($0) }.map { coveringWindows(over: $0, target: tpid) } ?? []
            if cov.isEmpty && axIsFront(ax) { break }
        }
    }
    let still = tw.flatMap { axFrame($0) }.map { coveringWindows(over: $0, target: tpid) } ?? []
    if !axIsFront(ax) || !still.isEmpty {
        let who = NSWorkspace.shared.frontmostApplication?.localizedName ?? "desconhecido"
        throw MErr("nao consegui trazer \(tn) para a frente (app da frente: \(who)\(still.isEmpty ? "" : "; ainda cobre: " + still.map { $0.name }.joined(separator: ", "))). Nada foi enviado\(notes.isEmpty ? "" : ". Feito: " + notes.joined(separator: "; "))")
    }
    if !allowDialog, let d = dialogOver(ax, tw) {
        throw MErr("dialogo na frente em \(tn): \(d); nao da para minimizar. Nao fechei nem cliquei em nada; tentei trazer a janela alvo para a frente e o dialogo continua bloqueando. Nada foi digitado/enviado. Se o pedido e para esse dialogo, use allowDialog:true\(notes.isEmpty ? "" : ". Feito antes: " + notes.joined(separator: "; "))")
    }
    return notes
}

func axPid(_ j: Json) throws -> pid_t {
    if let a = str(j, "app") { return try findApp(a).processIdentifier }
    guard let f = NSWorkspace.shared.frontmostApplication else { throw MErr("nenhum app na frente") }
    return f.processIdentifier
}
func focusedEl(_ pid: pid_t) -> AXUIElement? { asAX(axAttr(AXUIElementCreateApplication(pid), "AXFocusedUIElement")) }
func valueText(_ el: AXUIElement) -> String? {
    let v = axAttr(el, "AXValue")
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return "\(n)" }
    return nil
}
func occurrences(_ s: String, _ t: String) -> Int { t.isEmpty ? 0 : s.components(separatedBy: t).count - 1 }

func aType(_ j: Json) throws -> Any {
    guard let text = str(j, "text") else { throw MErr("falta text") }
    let pid = try targetPid(j)
    var jd = j
    if jd["allowDialog"] == nil { jd["allowDialog"] = true } // digitar e para o campo focado, mesmo em dialogo/painel
    let notes = try frontGuard(jd)
    let verify = bool(j, "verify", true)
    let apid = try axPid(j)
    let norm: (String) -> String = { $0.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
    let want = norm(text)
    let before = verify ? focusedEl(apid).flatMap { valueText($0) }.map(norm) : nil
    let units = Array(text.utf16)
    var i = 0
    while i < units.count {
        var end = min(i + 12, units.count)
        if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
        let chunk = Array(units[i..<end])
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            ev?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            postKeyboard(ev, pid)
        }
        i = end
        usleep(8_000)
    }
    var d: Json = ["typed": text.count]
    if !notes.isEmpty { d["minimizadas"] = notes }
    if !verify { d["verified"] = false; d["reason"] = "verify:false"; return d }
    if want.isEmpty { d["verified"] = true; return d }
    let t0 = nowMs()
    var last: String? = nil
    var role = ""
    var exposes = false
    while true {
        usleep(50_000)
        guard let el = focusedEl(apid) else {
            if nowMs() - t0 > 400 { d["verified"] = false; d["reason"] = "nao ha elemento focado para ler"; return d }
            continue
        }
        role = axString(el, "AXRole") ?? ""
        if role == "AXSecureTextField" { d["verified"] = false; d["reason"] = "campo de senha: nao lido"; return d }
        if let v = valueText(el).map(norm) {
            exposes = true; last = v
            if occurrences(v, want) > occurrences(before ?? "", want) { d["verified"] = true; d["valueLength"] = v.count; return d }
        }
        if nowMs() - t0 > 400 { break }
    }
    // Fallback (paineis Abrir/Salvar ignoram keyboardSetUnicodeString): cola com Cmd+V via HID.
    let modal = findActiveModal(nil, AXUIElementCreateApplication(apid))
    var focus = focusedEl(apid)
    var focusRole = focus.flatMap { axString($0, "AXRole") } ?? ""
    if let f = focus, !(["AXTextField", "AXTextArea", "AXComboBox"].contains(focusRole)), let (m, _) = modal,
       let field = editableFieldIn(m) {
        // foco esta numa lista do painel: leva o foco para o campo de texto do painel
        if AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue) == .success {
            usleep(150_000)
            focus = focusedEl(apid) ?? field
            focusRole = axString(focus!, "AXRole") ?? ""
            d["focusedField"] = true
        }
        _ = f
    }
    let beforePaste = focus.flatMap { valueText($0) }.map(norm)
    pasteTextHID(text)
    usleep(200_000)
    d["method"] = "paste"
    if verify {
        let after = (focusedEl(apid) ?? focus).flatMap { valueText($0) }.map(norm)
        if let a = after, occurrences(a, want) > occurrences(beforePaste ?? "", want) {
            d["verified"] = true; d["valueLength"] = a.count; return d
        }
        if let a = after, a.contains(want) { d["verified"] = true; d["valueLength"] = a.count; return d }
        if after == nil {
            d["verified"] = false
            d["reason"] = "colei o texto com Cmd+V, mas o elemento focado (\(focusRole.isEmpty ? "?" : focusRole)) nao permite conferir; confira com ver_tela_mac"
            return d
        }
        throw MErr("tentei digitar e colar \(text.count) caracteres, mas o texto nao apareceu no campo focado (\(focusRole)); valor lido: \"\(String((after ?? "").suffix(80)))\"")
    }
    return d
}

let keyCodes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
    "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
    "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
    "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51,
    "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    "left": 123, "arrowleft": 123, "right": 124, "arrowright": 124, "down": 125, "arrowdown": 125, "up": 126, "arrowup": 126, "del": 51,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]

func aKey(_ j: Json) throws -> Any {
    var rawCombo = str(j, "combo") ?? str(j, "keys") ?? str(j, "key")
    if let rc = rawCombo, let mods = j["modifiers"] as? [String], !mods.isEmpty, !rc.contains("+") {
        rawCombo = (mods + [rc]).joined(separator: "+")
    }
    guard let combo = rawCombo?.trimmingCharacters(in: .whitespacesAndNewlines), !combo.isEmpty else {
        throw MErr("falta combo (ex: cmd+n)")
    }
    let parts = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    guard let k = parts.last, let code = keyCodes[k] else { throw MErr("tecla desconhecida em: \(combo)") }
    var flags: CGEventFlags = []
    for m in parts.dropLast() {
        switch m {
        case "cmd", "command": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "alt", "opt", "option": flags.insert(.maskAlternate)
        case "ctrl", "control": flags.insert(.maskControl)
        case "fn": flags.insert(.maskSecondaryFn)
        default: throw MErr("modificador desconhecido: \(m)")
        }
    }
    let pid = try targetPid(j)
    var jd = j
    if jd["allowDialog"] == nil { jd["allowDialog"] = true } // atalhos como cmd+shift+g / cmd+f agem no dialogo aberto
    let notes = try frontGuard(jd)
    let apid = try axPid(j)
    let before = focusedEl(apid)
    for down in [true, false] {
        let ev = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        ev?.flags = flags
        postKeyboard(ev, pid)
    }
    var d: Json = ["key": combo]
    if !notes.isEmpty { d["minimizadas"] = notes }
    let t0 = nowMs()
    var changed = false
    while true {
        usleep(50_000)
        if let b = before, let a = focusedEl(apid) { changed = !CFEqual(a, b) } else { changed = (before == nil) != (focusedEl(apid) == nil) }
        if changed || nowMs() - t0 > 300 { break }
    }
    d["focusChanged"] = changed
    if bool(j, "expectFocusChange", false) && !changed { throw MErr("a tecla \(combo) foi enviada, mas o foco nao mudou de elemento (esperado expectFocusChange)") }
    return d
}

func aClickAt(_ j: Json) throws -> Any {
    guard let x = dbl(j, "x"), let y = dbl(j, "y") else { throw MErr("falta x e y") }
    let p = CGPoint(x: x, y: y)
    let right = str(j, "button") == "right"
    let n = int(j, "clicks") ?? (bool(j, "doubleClick", false) ? 2 : 1)
    let (dt, ut, btn): (CGEventType, CGEventType, CGMouseButton) = right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(20_000)
    for k in 1...max(1, n) {
        for t in [dt, ut] {
            let ev = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: btn)
            ev?.setIntegerValueField(.mouseEventClickState, value: Int64(k))
            ev?.post(tap: .cghidEventTap)
        }
    }
    return ["ok": true, "x": Int(x), "y": Int(y), "clicked": [Int(x), Int(y)], "clicks": n] as Json
}

// menus: sem path lista a barra; com path lista o submenu; com press:true executa o item final.
func menuLevel(_ el: AXUIElement) -> [AXUIElement] {
    if axString(el, "AXRole") == "AXMenuBar" { return axChildren(el) }
    for k in axChildren(el) where axString(k, "AXRole") == "AXMenu" { return axChildren(k) }
    return []
}
func menuInfo(_ el: AXUIElement) -> Json {
    var j = Json()
    j["title"] = axString(el, "AXTitle") ?? ""
    j["enabled"] = (axAttr(el, "AXEnabled") as? Bool) ?? true
    if let c = axString(el, "AXMenuItemCmdChar"), !c.isEmpty { j["cmd"] = c }
    if let m = axString(el, "AXMenuItemMarkChar"), !m.isEmpty { j["mark"] = m }
    if !menuLevel(el).isEmpty { j["submenu"] = true }
    return j
}
func aMenu(_ j: Json) throws -> Any {
    let c = try ctx(j)
    guard let bar = asAX(axAttr(c.ax, "AXMenuBar")) else { throw MErr("o app nao expoe barra de menus") }
    var path: [String] = []
    if let arr = j["path"] as? [String] { path = arr }
    else if let s = str(j, "path") { path = s.components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) } }
    var cur = bar
    for t in path {
        let items = menuLevel(cur)
        let ft = fold(t)
        guard let n = items.first(where: { fold(axString($0, "AXTitle") ?? "") == ft }) ?? items.first(where: { !ft.isEmpty && fold(axString($0, "AXTitle") ?? "").contains(ft) })
        else { throw MErr("menu nao encontrado: \(t)") }
        cur = n
    }
    if bool(j, "press", false) {
        guard !path.isEmpty else { throw MErr("press precisa de path") }
        let e = AXUIElementPerformAction(cur, "AXPress" as CFString)
        if e != .success { throw MErr("press falhou: \(axErr(e))") }
        return ["pressed": path] as Json
    }
    let items = menuLevel(cur).map(menuInfo).filter { ($0["title"] as? String ?? "") != "" }
    return ["path": path, "items": items] as Json
}

// OCR
func windowID(pid: pid_t, frame: CGRect) -> CGWindowID? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: (CGWindowID, CGFloat)?
    for w in list {
        guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let bd = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
              let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
        let diff = abs(r.minX - frame.minX) + abs(r.minY - frame.minY) + abs(r.width - frame.width) + abs(r.height - frame.height)
        if best == nil || diff < best!.1 { best = (id, diff) }
    }
    if let b = best, b.1 < 40 { return b.0 }
    return nil
}

func aOcr(_ j: Json) throws -> Any {
    let tmp = NSTemporaryDirectory() + "macax-\(UUID().uuidString).png"
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    var origin = CGPoint.zero
    var size = CGSize.zero
    var args = ["-x", "-o"]
    var target = "screen"
    if let r = j["region"] as? [Double], r.count == 4 {
        args += ["-R\(Int(r[0])),\(Int(r[1])),\(Int(r[2])),\(Int(r[3]))"]
        origin = CGPoint(x: r[0], y: r[1]); size = CGSize(width: r[2], height: r[3]); target = "region"
    } else if str(j, "app") != nil && !bool(j, "screen", false) {
        let c = try ctx(j)
        let (i, w) = try pickWindow(j, c)
        guard let f = axFrame(w) else { throw MErr("janela sem frame") }
        guard let id = windowID(pid: c.run.processIdentifier, frame: f) else {
            throw MErr("janela nao esta visivel na tela (minimizada ou em outro Espaco)")
        }
        args += ["-l\(id)"]
        origin = f.origin; size = f.size; target = "window w\(i) de \(c.run.localizedName ?? "")"
    } else {
        args += ["-m"]
        let b = CGDisplayBounds(CGMainDisplayID())
        origin = b.origin; size = b.size
    }
    let t0 = nowMs()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = args + [tmp]
    try p.run(); p.waitUntilExit()
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: tmp) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw MErr("print falhou (confira a permissao de Gravacao de Tela)")
    }
    let capMs = nowMs() - t0
    let req = VNRecognizeTextRequest()
    req.recognitionLanguages = ["pt-BR", "en-US"]
    req.recognitionLevel = bool(j, "fast", false) ? .fast : .accurate
    req.usesLanguageCorrection = true
    try VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
    let minConf = Float(dbl(j, "minConfidence") ?? 0.0)
    var items: [Json] = []
    var lines: [String] = []
    for o in req.results ?? [] {
        guard let t = o.topCandidates(1).first, t.confidence >= minConf else { continue }
        let b = o.boundingBox
        let x = origin.x + b.minX * size.width
        let y = origin.y + (1 - b.maxY) * size.height
        let w = b.width * size.width, h = b.height * size.height
        items.append(["text": t.string, "conf": Double((t.confidence * 100).rounded()) / 100, "frame": frameArr(CGRect(x: x, y: y, width: w, height: h)),
                      "center": [Int((x + w / 2).rounded()), Int((y + h / 2).rounded())]])
        lines.append(t.string)
    }
    return ["target": target, "imagePx": [img.width, img.height], "captureMs": r1(capMs), "count": items.count,
            "text": lines.joined(separator: "\n"), "items": items] as Json
}

// MARK: cliques numerados
struct MarkCand {
    let path: String
    let role: String
    let text: String
    let vis: CGRect
}
let markRoles: Set<String> = ["AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
    "AXComboBox", "AXTextField", "AXTextArea", "AXSlider", "AXDisclosureTriangle", "AXIncrementor", "AXColorWell",
    "AXSwitch", "AXTab", "AXMenuItem", "AXRow"]
let markSkipRoles: Set<String> = ["AXWindow", "AXSheet", "AXScrollBar", "AXMenuBar", "AXMenu", "AXToolbar", "AXApplication", "AXSplitGroup"]

func descendantText(_ el: AXUIElement, _ depth: Int) -> String {
    if depth < 0 { return "" }
    for k in axChildren(el) {
        if axString(k, "AXRole") == "AXStaticText", let v = axString(k, "AXValue"), !v.isEmpty { return v }
        let t = descendantText(k, depth - 1)
        if !t.isEmpty { return t }
    }
    return ""
}

func rectArea(_ r: CGRect) -> CGFloat { max(0, r.width) * max(0, r.height) }
func rectJson(_ r: CGRect) -> [String: Int] {
    ["x": Int(r.minX.rounded()), "y": Int(r.minY.rounded()), "width": Int(r.width.rounded()), "height": Int(r.height.rounded())]
}

// Mantem os clicaveis visiveis dentro da area; descarta duplicatas (mesmo retangulo ou quase) ficando com o mais interno.
func filterMarks(_ cands: [MarkCand], limit: Int) -> [MarkCand] {
    func nested(_ a: MarkCand, _ b: MarkCand) -> Bool {
        a.path != b.path && (b.path.hasPrefix(a.path + "/") || a.path.hasPrefix(b.path + "/"))
    }
    let sorted = cands.sorted { a, b in
        let aa = cands.contains { $0.path != a.path && $0.path.hasPrefix(a.path + "/") }
        let bb = cands.contains { $0.path != b.path && $0.path.hasPrefix(b.path + "/") }
        if aa != bb { return !aa }
        return rectArea(a.vis) < rectArea(b.vis)
    }
    var kept: [MarkCand] = []
    for c in sorted {
        let dup = kept.contains { k in
            if nested(k, c) && abs(k.vis.midX - c.vis.midX) <= 3 && abs(k.vis.midY - c.vis.midY) <= 3 { return true }
            let inter = rectArea(k.vis.intersection(c.vis))
            let union = rectArea(k.vis) + rectArea(c.vis) - inter
            return union > 0 && inter / union > 0.85
        }
        if !dup { kept.append(c) }
    }
    // ordem de leitura: mesma linha quando os centros verticais estao a ate 10 pt
    let byY = kept.sorted { $0.vis.midY != $1.vis.midY ? $0.vis.midY < $1.vis.midY : $0.vis.minX < $1.vis.minX }
    var rows: [[MarkCand]] = []
    for c in byY {
        if let first = rows.last?.first, abs(c.vis.midY - first.vis.midY) <= 10 { rows[rows.count - 1].append(c) }
        else { rows.append([c]) }
    }
    return Array(rows.flatMap { $0.sorted { $0.vis.minX < $1.vis.minX } }.prefix(limit))
}

func findActiveModal(_ win: AXUIElement?, _ app: AXUIElement) -> (AXUIElement, String)? {
    let modalSubroles: Set<String> = ["AXSheet", "AXDialog", "AXSystemDialog"]
    func sheetsIn(_ w: AXUIElement, _ wp: String) -> (AXUIElement, String)? {
        if let sheets = axAttr(w, "AXSheets") as? [AXUIElement], let sh = sheets.first, let f = axFrame(sh), f.width > 20, f.height > 20 {
            return (sh, wp + "/sheet")
        }
        for (idx, ch) in axChildren(w).enumerated() {
            let role = axString(ch, "AXRole") ?? ""
            let sub = axString(ch, "AXSubrole") ?? ""
            if (role == "AXSheet" || modalSubroles.contains(sub)), let f = axFrame(ch), f.width > 20, f.height > 20 {
                return (ch, wp + "/\(idx)")
            }
        }
        return nil
    }
    if let w = win {
        if let m = sheetsIn(w, "w0") { return m }
        let sub = axString(w, "AXSubrole") ?? ""
        let role = axString(w, "AXRole") ?? ""
        if role == "AXSheet" || modalSubroles.contains(sub) { return (w, "w0") }
    }
    for (i, w) in axWindows(app).enumerated() {
        if let m = sheetsIn(w, "w\(i)") { return m }
    }
    for (i, w) in axWindows(app).enumerated() {
        let sub = axString(w, "AXSubrole") ?? ""
        let role = axString(w, "AXRole") ?? ""
        let ident = axString(w, "AXIdentifier") ?? ""
        if role == "AXSheet" || modalSubroles.contains(sub) || ident.contains("open-panel") || ident.contains("save-panel") {
            if let f = axFrame(w), f.width > 20, f.height > 20 { return (w, "w\(i)") }
        }
    }
    return nil
}

func collectMarks(_ j: Json, _ c: Ctx) throws -> (target: String, area: CGRect, origin: CGPoint, args: [String], marks: [MarkCand], modal: Bool) {
    var origin = CGPoint.zero
    var args = ["-x", "-o"]
    var target = "screen"
    var root: AXUIElement
    var rp: String
    if bool(j, "screen", false) {
        let b = CGDisplayBounds(CGMainDisplayID())
        origin = b.origin
        args += ["-m"]
        root = c.ax; rp = "a"
    } else {
        let (i, w) = try pickWindow(j, c)
        guard let f = axFrame(w) else { throw MErr("janela sem frame") }
        guard let id = windowID(pid: c.run.processIdentifier, frame: f) else {
            throw MErr("janela nao esta visivel na tela (minimizada ou em outro Espaco)")
        }
        args += ["-l\(id)"]
        origin = f.origin
        root = w; rp = "w\(i)"
        target = "window w\(i) de \(c.run.localizedName ?? "")"
    }
    var area = CGRect(origin: origin, size: CGDisplayBounds(CGMainDisplayID()).size)
    if !bool(j, "screen", false) {
        guard let f = axFrame(root) else { throw MErr("janela sem frame") }
        area = f
    }
    var isModal = false
    if let (modalEl, modalPath) = findActiveModal(bool(j, "screen", false) ? nil : root, c.ax) {
        root = modalEl
        rp = modalPath
        isModal = true
        if let mf = axFrame(modalEl), mf.width > 20, mf.height > 20 {
            // Atualiza area/origin/captura para o retangulo real do modal (AXSheet / AXDialog / NSOpenPanel)
            area = mf
            origin = mf.origin
            if let mid = windowID(pid: c.run.processIdentifier, frame: mf) {
                args = ["-x", "-o", "-l\(mid)"]
            } else {
                args = ["-x", "-o", "-R\(Int(mf.minX.rounded())),\(Int(mf.minY.rounded())),\(Int(mf.width.rounded())),\(Int(mf.height.rounded()))"]
            }
            target = target + " [modal]"
        }
    }
    var cands: [MarkCand] = []
    let walker = Walker(maxNodes: int(j, "maxNodes") ?? 6000, timeoutMs: dbl(j, "searchMs") ?? 8000)
    _ = walker.walk(root, rp, 0, int(j, "depth") ?? 30) { el, p, _, inf in
        let role = inf["role"] as? String ?? ""
        if role == "AXMenuBar" || role == "AXMenu" { return false } // menus fechados nao aparecem no print
        guard let f = inf["frame"] as? [Int], f.count == 4 else { return true }
        let frame = CGRect(x: f[0], y: f[1], width: f[2], height: f[3])
        if frame.width < 3 || frame.height < 3 { return true }
        if (inf["enabled"] as? Bool) == false { return true }
        var clickableRole = markRoles.contains(role)
        if !clickableRole && !markSkipRoles.contains(role) && role != "AXStaticText" {
            var acts: CFArray?
            AXUIElementCopyActionNames(el, &acts)
            clickableRole = ((acts as? [String]) ?? []).contains("AXPress")
        }
        guard clickableRole else { return true }
        let vis = frame.intersection(area)
        if vis.isNull || vis.width < 3 || vis.height < 3 { return true }
        // coberto por outra coisa (outra janela, popover): o elemento sob o centro precisa ser ele ou um descendente
        // Em modais (AXSheet / NSOpenPanel XPC), pula hit-test pois o modal ja esta na frente e XPC quebra CFEqual
        var hitEl: AXUIElement?
        if !isModal, AXUIElementCopyElementAtPosition(c.ax, Float(vis.midX), Float(vis.midY), &hitEl) == .success, let h = hitEl {
            var cur: AXUIElement? = h
            var related = false
            for _ in 0..<12 {
                guard let e = cur else { break }
                if CFEqual(e, el) { related = true; break }
                cur = asAX(axAttr(e, "AXParent"))
            }
            if !related { return true }
        }
        let field = ["AXTextField", "AXTextArea", "AXComboBox"].contains(role)
        var text = (inf["title"] as? String) ?? (inf["desc"] as? String) ?? (field ? (inf["value"] as? String ?? "") : "")
        if text.isEmpty && (role == "AXRow" || role == "AXCell") { text = descendantText(el, 3) }
        cands.append(MarkCand(path: p, role: role, text: String(text.prefix(80)), vis: vis))
        return true
    }
    let marks = filterMarks(cands, limit: int(j, "limit") ?? 150)
    return (target, area, origin, args, marks, isModal)
}

func drawMarks(_ img: CGImage, _ marks: [MarkCand], origin: CGPoint, area: CGRect) throws -> Data {
    let w = img.width, h = img.height
    let scale = CGFloat(w) / max(1, area.width)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw MErr("nao consegui preparar a imagem")
    }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    for (i, m) in marks.enumerated() {
        let n = i + 1
        let label = NSAttributedString(string: String(n), attributes: [
            .font: NSFont.boldSystemFont(ofSize: (n >= 100 ? 10 : 12) * scale),
            .foregroundColor: NSColor.black,
        ])
        let ts = label.size()
        let padX = 3 * scale, padY = 2 * scale
        let bw = max(ts.width + padX * 2, 16 * scale), bh = ts.height + padY * 2
        // canto superior esquerdo do elemento, um pouco para fora; coordenadas da imagem com origem embaixo (CG)
        let left = (m.vis.minX - origin.x) * scale
        let top = (m.vis.minY - origin.y) * scale
        var x = left - bw * 0.6
        var yTop = top - bh * 0.6
        x = max(2, min(x, CGFloat(w) - bw - 2))
        yTop = max(2, min(yTop, CGFloat(h) - bh - 2))
        let rect = CGRect(x: x, y: CGFloat(h) - yTop - bh, width: bw, height: bh)
        let outline = NSBezierPath(roundedRect: rect.insetBy(dx: -1.5 * scale, dy: -1.5 * scale), xRadius: 4 * scale, yRadius: 4 * scale)
        NSColor.white.setFill(); outline.fill()
        let badge = NSBezierPath(roundedRect: rect, xRadius: 3 * scale, yRadius: 3 * scale)
        NSColor(calibratedRed: 1, green: 0.83, blue: 0, alpha: 1).setFill(); badge.fill()
        NSColor.black.setStroke(); badge.lineWidth = 1.5 * scale; badge.stroke()
        label.draw(at: CGPoint(x: rect.midX - ts.width / 2, y: rect.midY - ts.height / 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let out = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else {
        throw MErr("nao consegui gerar o PNG")
    }
    return png
}

func marksDir() -> String {
    let d = NSHomeDirectory() + "/.skybridge-tmp"
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return d
}
func expandPath(_ p: String) -> String { (p as NSString).expandingTildeInPath }

func aNumberedScreenshot(_ j: Json) throws -> Any {
    guard CGPreflightScreenCaptureAccess() else { throw MErr("sem permissao de Gravacao de Tela para este processo (rode a acao status)") }
    let c = try ctx(j)
    let r = try collectMarks(j, c)
    let tmp = NSTemporaryDirectory() + "macax-\(UUID().uuidString).png"
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = r.args + [tmp]
    try p.run(); p.waitUntilExit()
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: tmp) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw MErr("print falhou (confira a permissao de Gravacao de Tela)")
    }
    let outPath = expandPath(str(j, "out") ?? (marksDir() + "/cliques-numerados.png"))
    let mapPath = expandPath(str(j, "map") ?? (marksDir() + "/cliques-numerados.json"))
    try drawMarks(img, r.marks, origin: r.origin, area: r.area).write(to: URL(fileURLWithPath: outPath))
    var items: [Json] = []
    for (i, m) in r.marks.enumerated() {
        items.append(["number": i + 1, "role": m.role, "text": m.text, "path": m.path,
                      "cx": Int(m.vis.midX.rounded()), "cy": Int(m.vis.midY.rounded()), "rect": rectJson(m.vis)])
    }
    let map: Json = ["app": c.run.localizedName ?? "", "pid": Int(c.run.processIdentifier), "target": r.target, "modal": r.modal,
                     "image": outPath, "createdAt": ISO8601DateFormatter().string(from: Date()), "count": items.count, "items": items]
    let data = try JSONSerialization.data(withJSONObject: map, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try data.write(to: URL(fileURLWithPath: mapPath))
    var out = map
    out["map"] = mapPath
    out["imagePx"] = [img.width, img.height]
    return out
}

func aClickNumber(_ j: Json) throws -> Any {
    guard let n = int(j, "number") ?? int(j, "n"), n >= 1 else { throw MErr("falta number (inteiro a partir de 1)") }
    let mapPath = expandPath(str(j, "map") ?? (marksDir() + "/cliques-numerados.json"))
    guard let data = FileManager.default.contents(atPath: mapPath),
          let map = (try? JSONSerialization.jsonObject(with: data)) as? Json,
          let items = map["items"] as? [Json] else {
        throw MErr("ainda nao ha print numerado (\(mapPath)); rode numbered_screenshot antes")
    }
    guard let item = items.first(where: { ($0["number"] as? Int) == n }) else {
        throw MErr("numero \(n) nao existe no ultimo print numerado (1 a \(items.count))")
    }
    guard let cx = dbl(item, "cx"), let cy = dbl(item, "cy") else { throw MErr("item \(n) sem coordenadas no mapa") }
    var d: Json = ["number": n, "role": item["role"] ?? "", "text": item["text"] ?? "", "path": item["path"] ?? ""]
    if bool(j, "dry", false) { d["wouldClick"] = [Int(cx), Int(cy)]; return d }
    var click: Json = ["x": cx, "y": cy]
    if let b = str(j, "button") { click["button"] = b }
    if let k = int(j, "clicks") { click["clicks"] = k }
    if bool(j, "doubleClick", false) { click["clicks"] = 2 }
    let res = try aClickAt(click) as? Json ?? [:]
    for (k, v) in res { d[k] = v }
    return d
}

// MARK: despacho
let handlers: [String: (Json) throws -> Any] = [
    "status": aStatus, "apps": aApps, "open_app": aOpenApp, "windows": aWindows, "tree": aTree, "find": aFind, "press": aPress,
    "focus": aFocus, "type": aType, "key": aKey, "menu": aMenu, "wait_for": aWaitFor, "ocr": aOcr, "click_at": aClickAt, "click": aClickAt, "enable_ax": aEnableAx,
    "numbered_screenshot": aNumberedScreenshot, "click_number": aClickNumber,
    "sleep": { j in usleep(UInt32((dbl(j, "ms") ?? 100) * 1000)); return ["slept": dbl(j, "ms") ?? 100] as Json },
]

func runStep(_ j: Json) -> Json {
    let t0 = nowMs()
    let a = str(j, "action") ?? ""
    var out: Json = ["action": a]
    do {
        guard let h = handlers[a] else { throw MErr(a.isEmpty ? "falta action" : "acao desconhecida: \(a)") }
        out["data"] = try h(j)
        out["ok"] = true
    } catch {
        out["ok"] = false
        out["error"] = (error as? MErr)?.description ?? "\(error)"
    }
    out["ms"] = r1(nowMs() - t0)
    return out
}

func runBatch(_ j: Json) -> Json {
    let t0 = nowMs()
    let steps = (j["steps"] as? [Json]) ?? []
    let stop = bool(j, "stopOnError", true)
    var defaults = j
    for k in ["action", "steps", "stopOnError"] { defaults.removeValue(forKey: k) }
    var results: [Json] = []
    var ok = true
    for (i, s) in steps.enumerated() {
        let r = runStep(defaults.merging(s) { _, new in new })
        results.append(r)
        if (r["ok"] as? Bool) != true { ok = false; if stop { return ["action": "batch", "ok": false, "ms": r1(nowMs() - t0), "stoppedAt": i, "steps": results] } }
    }
    return ["action": "batch", "ok": ok, "ms": r1(nowMs() - t0), "steps": results]
}

func emit(_ o: Json, pretty: Bool) {
    var opts: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
    if pretty { opts.insert(.prettyPrinted) }
    if let d = try? JSONSerialization.data(withJSONObject: o, options: opts) {
        FileHandle.standardOutput.write(d); FileHandle.standardOutput.write("\n".data(using: .utf8)!)
    }
}

let argv = Array(CommandLine.arguments.dropFirst())
let pretty = argv.contains("--pretty")
let rest = argv.filter { !$0.hasPrefix("--") }
var raw: Data
if let a = rest.first, a != "-" { raw = a.data(using: .utf8)! } else { raw = FileHandle.standardInput.readDataToEndOfFile() }
guard let parsed = try? JSONSerialization.jsonObject(with: raw), let cmd = parsed as? Json else {
    emit(["ok": false, "ms": 0, "error": "JSON invalido. Ex: {\"action\":\"apps\"}"], pretty: pretty); exit(2)
}
AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 2.0)
let res = str(cmd, "action") == "batch" ? runBatch(cmd) : runStep(cmd)
emit(res, pretty: pretty)
exit((res["ok"] as? Bool) == true ? 0 : 1)

