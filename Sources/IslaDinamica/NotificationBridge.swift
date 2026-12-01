import AppKit
import ApplicationServices

/// Puente con el Centro de notificaciones de macOS (por Accesibilidad): ve los avisos de AirDrop y de llamadas (iPhone/FaceTime),
/// los muestra en la isla y pulsa por ti «Aceptar», «Rechazar» o «Contestar» en el aviso original.
/// macOS no ofrece ninguna API para aceptar AirDrop ni contestar llamadas; esta es la única vía para una app de terceros.
final class NotificationBridge {
    enum Kind { case airdrop, call }

    struct Banner {
        let id: String
        let kind: Kind
        let app: String
        let title: String
        let body: String
        let accept: (() -> Void)?
        let decline: (() -> Void)?
    }

    var onBanner: ((Banner) -> Void)?
    var onGone: ((String) -> Void)?

    private var observer: AXObserver?
    private var ncPID: pid_t = 0
    private var known: [String: Banner] = [:]
    private var watch: Timer?
    private var retry: Timer?

    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestTrust() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    // MARK: arranque
    /// Arranca ya o, si falta el permiso de Accesibilidad, espera a que se conceda (sin molestar con avisos).
    func start() {
        if attach() { return }
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] t in
            if self?.attach() == true { t.invalidate(); self?.retry = nil }
        }
        retry?.tolerance = 2
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.notificationcenterui" { self?.observer = nil; _ = self?.attach() }
        }
    }

    @discardableResult private func attach() -> Bool {
        guard Self.trusted, observer == nil,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return false }
        ncPID = app.processIdentifier
        let ax = AXUIElementCreateApplication(ncPID)
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, _, ref in
            guard let ref else { return }
            let me = Unmanaged<NotificationBridge>.fromOpaque(ref).takeUnretainedValue()
            DispatchQueue.main.async { me.scan() }
        }
        guard AXObserverCreate(ncPID, cb, &obs) == .success, let o = obs else { return false }
        let ref = Unmanaged.passUnretained(self).toOpaque()
        for n in ["AXLayoutChanged", "AXCreated", "AXWindowCreated", "AXUIElementDestroyed"] { AXObserverAddNotification(o, ax, n as CFString, ref) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode)
        observer = o
        scan()
        return true
    }

    // MARK: lectura de avisos
    private func scan() {
        guard ncPID != 0 else { return }
        let found = Self.banners(in: AXUIElementCreateApplication(ncPID))
        var seen = Set<String>()
        for b in found {
            seen.insert(b.id)
            if known[b.id] == nil { known[b.id] = b; onBanner?(b) }
        }
        for id in known.keys where !seen.contains(id) { known[id] = nil; onGone?(id) }
        // mientras haya un aviso a la vista, se vigila cada 0.7 s por si desaparece sin avisar
        if known.isEmpty { watch?.invalidate(); watch = nil }
        else if watch == nil {
            watch = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in self?.scan() }
            watch?.tolerance = 0.3
        }
    }

    // MARK: Accesibilidad
    private static func attr(_ e: AXUIElement, _ a: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let x = v else { return nil }
        return (x as? String) ?? (x as? NSNumber)?.stringValue
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success else { return [] }
        return (v as? [AXUIElement]) ?? []
    }
    private static func walk(_ e: AXUIElement, depth: Int = 0, _ f: (AXUIElement) -> Void) {
        f(e)
        if depth < 8 { for c in children(e) { walk(c, depth: depth + 1, f) } }
    }

    private static let acceptWords = ["aceptar", "contestar", "responder", "answer", "accept", "atender"]
    private static let declineWords = ["rechazar", "decline", "denegar", "ignorar", "colgar", "reject"]

    /// Todos los avisos de AirDrop y llamadas que hay ahora en pantalla.
    static func banners(in app: AXUIElement) -> [Banner] {
        var out: [Banner] = []
        for w in children(app) {
            walk(w) { el in
                guard let sub = attr(el, "AXSubrole"), sub.hasPrefix("AXNotificationCenter") else { return }
                let id = attr(el, "AXIdentifier") ?? UUID().uuidString
                let desc = attr(el, "AXDescription") ?? ""
                var title = "", subtitle = "", body = ""
                var buttons: [(String, AXUIElement)] = []
                walk(el) { c in
                    switch attr(c, "AXRole") ?? "" {
                    case "AXStaticText":
                        let v = attr(c, "AXValue") ?? ""
                        switch attr(c, "AXIdentifier") ?? "" { case "title": title = v; case "subtitle": subtitle = v; case "body": body = v; default: break }
                    case "AXButton", "AXMenuButton", "AXPopUpButton":
                        let t = attr(c, "AXTitle") ?? attr(c, "AXDescription") ?? attr(c, "AXValue") ?? ""
                        if !t.isEmpty { buttons.append((t, c)) }
                    default: break
                    }
                }
                let hay = (desc + " " + title + " " + subtitle + " " + body).lowercased()
                let appName = desc.components(separatedBy: ", ").first ?? ""
                // las acciones del aviso pueden ser botones dentro de él o «acciones personalizadas» del propio aviso
                var names: CFArray?
                AXUIElementCopyActionNames(el, &names)
                let actions = (names as? [String]) ?? []
                func press(_ words: [String]) -> (() -> Void)? {
                    if let b = buttons.first(where: { b in words.contains { b.0.lowercased().contains($0) } })?.1 { return { AXUIElementPerformAction(b, kAXPressAction as CFString) } }
                    if let a = actions.first(where: { a in words.contains { a.lowercased().contains($0) } }) { return { AXUIElementPerformAction(el, a as CFString) } }
                    return nil
                }
                let accept = press(acceptWords), decline = press(declineWords)
                let isCall = hay.contains("facetime") || hay.contains("llamada") || hay.contains("calling") || hay.contains("incoming call") || appName.lowercased().contains("teléfono") || appName.lowercased() == "phone"
                let isAirDrop = hay.contains("airdrop")
                guard isAirDrop || isCall else { return }
                out.append(Banner(id: id, kind: isCall ? .call : .airdrop, app: appName,
                                  title: title.isEmpty ? (subtitle.isEmpty ? appName : subtitle) : title,
                                  body: [subtitle, body].filter { !$0.isEmpty && $0 != title }.joined(separator: " · "),
                                  accept: accept, decline: decline))
            }
        }
        return out
    }

    // MARK: acciones
    func accept(_ b: Banner) { b.accept?() }
    func decline(_ b: Banner) { b.decline?() }
    func banner(_ id: String) -> Banner? { known[id] }
}
