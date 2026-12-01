import AppKit
import SwiftUI
import Combine

/// Ventana transparente anclada al notch: no roba el foco, está por encima de la barra de menús y de las apps a pantalla completa.
final class IslandPanel: NSPanel {
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }   // deja subir hasta el borde
}

final class IslandController: NSObject {
    let m = IslandModel()
    let hud = SystemHUDService()
    let bluetooth = BluetoothService()
    let focus = FocusService()
    let bridge = NotificationBridge()
    let panels = ShelfPanels()
    private let shake = ShakeDetector()
    private var shelfOpenedThisDrag = false
    private var shotQuery: NSMetadataQuery?
    private var shotsSeen = Set<String>()

    private var panel: IslandPanel!
    private var screen: NSScreen?
    private var host: NSHostingView<IslandRoot>!
    private var gMon: Any?, lMon: Any?
    private var cancellables = Set<AnyCancellable>()
    private var hoverWork: DispatchWorkItem?, collapseWork: DispatchWorkItem?, transientWork: DispatchWorkItem?
    private var dragCount = 0, dragging = false, locked = false
    private var lastTab: IslandModel.Tab = .music
    private let panelSize = NSSize(width: 700, height: 420)
    private let open = Animation.spring(response: 0.46, dampingFraction: 0.74)
    private let close = Animation.spring(response: 0.40, dampingFraction: 0.86)

    // MARK: arranque
    func start() {
        m.expand = { [weak self] t in self?.expand(t) }
        m.collapse = { [weak self] in self?.collapse() }
        m.focusSearch = { [weak self] in self?.makeKey() }
        m.bridgeAction = { [weak self] id, accept in
            guard let self, let b = self.bridge.banner(id) else { self?.endBridge(id); return }
            if accept { self.bridge.accept(b) } else { self.bridge.decline(b) }
            self.endBridge(id)
        }

        let root = IslandRoot(m: m, np: m.np, timer: m.timer, battery: m.battery, claude: m.claude, code: m.code)
        host = NSHostingView(rootView: root)
        host.safeAreaRegions = []
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor

        panel = IslandPanel(contentRect: NSRect(origin: .zero, size: panelSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, self.m.phase == .expanded, self.m.tab == .search || (self.m.tab == .claude && self.m.claudeTyping && self.m.claude.phase == .idle), self.panel.allowKey else { return }
            self.collapse()
        }
        refreshScreen()
        wireServices()
        observeSystem()
        installMouseMonitors()
        m.np.start(); m.battery.start(); hud.start(); bluetooth.start(); m.cal.start(); focus.start(); m.code.start(); m.classes.start()
        if Pref.bool("bridge") { bridge.start() }
        updateScreenshotWatch()
        updateBase()
    }

    func stop() { m.np.stop(); hud.stop() }

    // MARK: pantalla
    func refreshScreen() {
        guard let (s, info) = NotchGeometry.find() else { panel.orderOut(nil); screen = nil; return }
        screen = s
        m.notchW = info.width; m.notchH = info.height
        panel.setFrame(NSRect(x: s.frame.midX - panelSize.width / 2, y: s.frame.maxY - panelSize.height, width: panelSize.width, height: panelSize.height), display: true)
        panel.orderFrontRegardless()
    }

    // MARK: servicios → isla
    private func wireServices() {
        m.np.onTrackChange = { [weak self] in if Pref.bool("nowPlaying") && Pref.bool("peekOnTrack") { self?.show(.track, 3.6) } }
        m.np.onPlayState = { [weak self] _ in self?.updateBase() }
        m.np.onSession = { [weak self] in self?.updateBase() }
        m.claude.onChange = { [weak self] in self?.updateBase() }
        m.code.onChange = { [weak self] in
            guard let self else { return }
            // si ya no hay nadie esperando permiso, el aviso se quita solo
            if case .codeWaiting = self.m.transient, self.m.code.waiting.isEmpty { withAnimation(self.close) { self.m.transient = nil } }
            self.updateBase()
        }
        m.classes.onAlert = { [weak self] t in if Pref.bool("classes") { self?.show(t, 7) } }
        m.code.onWaiting = { [weak self] s in
            guard Pref.bool("codeLive"), let self else { return }
            self.show(.codeWaiting(s.project, s.message.isEmpty ? "necesita permiso" : s.message), 120)
        }
        m.code.onDone = { [weak self] s in
            guard Pref.bool("codeLive"), let self else { return }
            let dur = (s.finished ?? Date()).timeIntervalSince(s.start)
            guard dur >= Pref.double("codeMinSecs") else { return }                 // las respuestas cortas no molestan
            self.show(.codeDone(s.project, ClaudeCodeService.format(dur)), 5.5)
        }
        m.battery.onPlugChange = { [weak self] plugged in
            guard Pref.bool("battery"), let self else { return }
            self.show(.charging(self.m.battery.percent, plugged), 3.2)
        }
        m.battery.onLow = { [weak self] p in if Pref.bool("battery") { self?.show(.lowBattery(p), 4.5) } }
        hud.onVolume = { [weak self] v, mute in self?.show(.volume(v, mute), 1.7) }
        hud.onBrightness = { [weak self] b in self?.show(.brightness(b), 1.7) }
        focus.onChange = { [weak self] on in if Pref.bool("focus") { self?.show(.focus(on), 2.4) } }
        bridge.onBanner = { [weak self] b in
            guard Pref.bool("bridge") else { return }
            let t: IslandModel.Transient = b.kind == .call ? .call(b.id, b.title, b.body.isEmpty ? "Llamada entrante" : b.body) : .airdrop(b.id, b.title, b.body.isEmpty ? "quiere compartir contigo" : b.body)
            self?.showBridge(t, id: b.id, kind: b.kind)
        }
        bridge.onGone = { [weak self] id in self?.endBridge(id) }
        bluetooth.onConnect = { [weak self] n, b, k in if Pref.bool("bluetooth") { self?.show(.bluetooth(n, b, k), 4.5) } }
        m.timer.onDone = { [weak self] in self?.show(.timerDone, 14) }
        m.timer.$running.merge(with: m.timer.$paused).sink { [weak self] _ in DispatchQueue.main.async { self?.updateBase() } }.store(in: &cancellables)
    }

    // MARK: sistema (abrir la tapa, bloquear, pantallas)
    private func observeSystem() {
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter, dn = DistributedNotificationCenter.default()
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.refreshScreen() }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.refreshScreen()
            self.m.np.stop(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.m.np.start() }
            // si macOS no pide contraseña al abrir la tapa no habrá aviso de «desbloqueado»: se muestra aquí
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                guard let self, !self.locked, Pref.bool("unlock") else { return }
                self.show(.unlock, 1.7)
            }
        }
        dn.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.panel.orderFrontRegardless() }
        dn.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = false
            guard Pref.bool("unlock") else { return }
            self?.refreshScreen()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.show(.unlock, 1.7) }
        }
        if UserDefaults.standard.bool(forKey: "debug") {
            FileManager.default.createFile(atPath: "/tmp/isla_state.log", contents: nil)
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                guard let self, let h = FileHandle(forWritingAtPath: "/tmp/isla_state.log") else { return }
                h.seekToEndOfFile()
                let np = self.m.np
                let line = "\(Date().timeIntervalSince1970)|phase=\(self.m.phase)|title=\(np.title)|art=\(np.artwork != nil)|playing=\(np.playing)|visible=\(np.sessionVisible)|artv=\(np.artVersion)|artsz=\(np.artwork?.size.width ?? 0)|bd=\(np.backdrop != nil)|live=\(AudioLevelService.shared.live)|lv=\(AudioLevelService.shared.last.map { String(format: "%.2f", $0) }.joined(separator: ","))\n"
                h.write(line.data(using: .utf8)!); h.closeFile()
            }
            dn.addObserver(forName: NSNotification.Name("com.isladinamica.debug"), object: nil, queue: .main) { [weak self] n in self?.debug(n.userInfo?["cmd"] as? String ?? "") }
        }
    }

    private func debug(_ c: String) {
        let p = c.split(separator: ":").map(String.init)
        switch p.first ?? "" {
        case "expand": expand(IslandModel.Tab(rawValue: p.count > 1 ? p[1] : "") )
        case "collapse": collapse()
        case "volume": show(.volume(Float(p.count > 1 ? Double(p[1]) ?? 0.5 : 0.5), false), 6)
        case "brightness": show(.brightness(0.7), 6)
        case "charging": show(.charging(m.battery.percent, true), 6)
        case "low": show(.lowBattery(18), 6)
        case "unlock": show(.unlock, 6)
        case "focus": show(.focus(true), 6)
        case "bluetooth": show(.bluetooth("AirPods", 78, "airpodspro"), 8)
        case "track": show(.track, 8)
        case "done": show(.timerDone, 10)
        case "drop": enterDrop()
        case "shelf":
            let dir = URL(fileURLWithPath: "/tmp/isla_shelf_test"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var files: [URL] = []
            for n in ["informe.txt", "foto.png", "apuntes.pdf"] { let u = dir.appendingPathComponent(n); if !FileManager.default.fileExists(atPath: u.path) { try? "prueba \(n)".write(to: u, atomically: true, encoding: .utf8) }; files.append(u) }
            let f = NSScreen.main?.frame ?? .zero
            panels.newShelf(near: NSPoint(x: f.midX - 200, y: f.midY), items: p.count > 1 && p[1] == "vacia" ? [] : files)
        case "shelfmove":
            if let sh = panels.topShelf { _ = sh.transfer(to: URL(fileURLWithPath: "/tmp/isla_shelf_dest"), copy: p.count > 1 && p[1] == "copy") }
        case "shelfframe":
            let h = NSScreen.main?.frame.height ?? 956
            if let f = panels.topFrame { try? "\(Int(f.midX)) \(Int(h - f.maxY + 105)) \(panels.topShelf?.items.map(\.lastPathComponent).joined(separator: ",") ?? "")".write(toFile: "/tmp/isla_shelf_frame.txt", atomically: true, encoding: .utf8) } else { try? "ninguna".write(toFile: "/tmp/isla_shelf_frame.txt", atomically: true, encoding: .utf8) }
        case "shelfclose": panels.closeAll()
        case "shelfclip": clipboardShelf()
        case "shake":
            let d = ShakeDetector(); var hit = false
            let zigzag: [Double] = [0, 60, 120, 60, 0, 60, 120, 60, 0, 60, 120, 60, 0]
            for x in zigzag { if d.feed(CGFloat(x)) { hit = true } }
            let n = ShakeDetector(); var temblor = false
            for x in [0.0, 5, 0, 5, 0, 5, 0, 5, 0, 5] { if n.feed(CGFloat(x)) { temblor = true } }
            NSLog("ISLA-SHAKE agitar=\(hit) temblor=\(temblor)")
            try? "agitar=\(hit) temblor=\(temblor)".write(toFile: "/tmp/isla_shake.txt", atomically: true, encoding: .utf8)
        case "claude": toggleClaude()
        case "examtest": show(.exam("Logística y almacenamiento", "mañana"), 6)
        case "codetest":
            let ev = p.count > 1 ? p[1] : "UserPromptSubmit"
            let json = "{\"session_id\":\"test1\",\"hook_event_name\":\"\(ev)\",\"cwd\":\"/Users/ejemplo/proyecto\",\"tool_name\":\"Bash\",\"message\":\"Claude needs your permission to use Bash\"}"
            let sh = Process(); sh.executableURL = URL(fileURLWithPath: "/bin/bash"); sh.arguments = ["-c", "echo '\(json)' | \"$HOME/.claude/hooks/isla_claude_evento.sh\""]
            try? sh.run(); sh.waitUntilExit()
        case "fakeairdrop": showBridge(.airdrop("fake", "iPhone de María", "quiere compartir 1 foto"), id: "fake", kind: .airdrop)
        case "fakecall": showBridge(.call("fake", "Mamá", "Llamada de iPhone"), id: "fake", kind: .call)
        case "ask": expand(.claude); m.claude.send(typed: p.dropFirst().joined(separator: ":"))
        case "toggle": m.np.togglePlay()
        case "next": m.np.next()
        case "seek": m.np.seek(to: Double(p.count > 1 ? p[1] : "60") ?? 60)
        case "timer": m.timer.start(minutes: p.count > 1 ? Double(p[1]) ?? 5 : 5)
        default: break
        }
    }

    // MARK: fases
    private var wantsCompact: Bool { (Pref.bool("nowPlaying") && m.np.sessionVisible) || m.timer.active || m.claude.phase != .idle || (Pref.bool("codeLive") && m.code.active) }

    func updateBase() {
        guard m.phase != .expanded, m.phase != .drop else { return }
        let target: IslandModel.Phase
        if let t = m.transient { target = t.isHUD ? .hud : .peek }
        else { target = wantsCompact ? .compact : .idle }
        if target != m.phase { withAnimation(target == .idle || target == .compact ? close : open) { m.phase = target } }
        if m.phase == .idle || m.phase == .compact { panel.ignoresMouseEvents = true }
    }

    func show(_ t: IslandModel.Transient, _ seconds: TimeInterval) {
        guard screen != nil else { return }
        if m.phase == .expanded || m.phase == .drop { return }          // no se interrumpe lo que el usuario está usando
        transientWork?.cancel()
        withAnimation(open) { m.transient = t }
        updateBase()
        if Pref.bool("haptics"), t == .timerDone || { if case .bluetooth = t { return true }; return false }() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(self.close) { self.m.transient = nil }
            self.updateBase()
        }
        transientWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    // MARK: AirDrop y llamadas (avisos del sistema)
    private var bridgeID: String?
    private func showBridge(_ t: IslandModel.Transient, id: String, kind: NotificationBridge.Kind) {
        guard screen != nil else { return }
        bridgeID = id
        if m.phase == .expanded || m.phase == .drop { collapse() }          // un aviso de llamada o AirDrop interrumpe lo que sea
        transientWork?.cancel()
        withAnimation(open) { m.transient = t }
        updateBase()
        if Pref.bool("haptics") { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        let w = DispatchWorkItem { [weak self] in self?.endBridge(id) }
        transientWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (kind == .call ? 60 : 45), execute: w)
    }
    private func endBridge(_ id: String) {
        guard bridgeID == id else { return }
        bridgeID = nil; transientWork?.cancel()
        withAnimation(close) { m.transient = nil }
        updateBase()
    }

    func expand(_ tab: IslandModel.Tab?) {
        guard screen != nil else { return }
        hoverWork?.cancel(); collapseWork?.cancel(); transientWork?.cancel()
        let was = m.phase == .expanded
        var t = tab ?? (m.np.hasTrack ? .music : (lastTab == .music ? .calendar : lastTab))
        if !TabPrefs.isOn(t) { t = TabPrefs.visible().first ?? .calendar }               // función quitada desde Ajustes
        lastTab = t
        if t == .search { m.searchRows = 0 }
        withAnimation(open) { m.transient = nil; m.tab = t; m.phase = .expanded }
        panel.ignoresMouseEvents = false
        if !was && Pref.bool("haptics") { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
        if t == .search { makeKey() }
        else if t == .claude { panel.allowKey = true }          // se podrá escribir al hacer clic en el campo (sin quitar el foco antes)
        else if panel.isKeyWindow || panel.allowKey { releaseKey() }
    }

    func collapse() {
        hoverWork?.cancel(); collapseWork?.cancel()
        releaseKey()
        m.search.reset()
        withAnimation(close) { m.phase = .idle; m.transient = nil }
        updateBase()
    }

    func enterDrop() {
        guard screen != nil, Pref.bool("shelf"), m.phase != .expanded else { return }
        hoverWork?.cancel(); transientWork?.cancel()
        withAnimation(open) { m.transient = nil; m.phase = .drop; m.dropHover = 0 }
        panel.ignoresMouseEvents = false
    }

    private func makeKey() {
        panel.allowKey = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    private func releaseKey() {
        guard panel.allowKey else { return }
        panel.allowKey = false
        panel.resignKey()
        NSApp.deactivate()
    }

    /// Control+Opción+C: abre la pestaña de Claude y empieza (o termina) de escuchar.
    func toggleClaude() {
        guard TabPrefs.isOn(.claude) else { return }
        if !(m.phase == .expanded && m.tab == .claude) { expand(.claude) }
        m.claude.toggle()
    }

    // MARK: estanterías flotantes (como Dropover)
    func newShelfAtCursor() { panels.newShelf(near: NSEvent.mouseLocation) }
    func clipboardShelf() {
        let items = ShelfIngest.fromPasteboard()
        guard !items.isEmpty else { return }
        panels.newShelf(near: NSEvent.mouseLocation, items: items)
    }
    func reopenShelf() { panels.reopenLast(near: NSEvent.mouseLocation) }
    func cycleShelves() { panels.cycle() }
    func toggleShelves() { panels.toggleHidden() }

    /// Estantería con cada captura de pantalla nueva (opcional, como en Dropover).
    func updateScreenshotWatch() {
        if Pref.bool("shelfScreens") {
            guard shotQuery == nil else { return }
            let q = NSMetadataQuery()
            q.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
            q.searchScopes = [NSMetadataQueryUserHomeScope]
            q.sortDescriptors = [NSSortDescriptor(key: "kMDItemFSCreationDate", ascending: false)]
            NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
                for case let i as NSMetadataItem in q.results { if let p = i.value(forAttribute: kMDItemPath as String) as? String { self?.shotsSeen.insert(p) } }
            }
            NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { [weak self] _ in
                guard let self else { return }
                for case let i as NSMetadataItem in q.results {
                    guard let p = i.value(forAttribute: kMDItemPath as String) as? String, !self.shotsSeen.contains(p) else { continue }
                    self.shotsSeen.insert(p)
                    let f = NSScreen.main?.frame ?? .zero
                    self.panels.newShelf(near: NSPoint(x: f.maxX - 480, y: f.maxY - 260), items: [URL(fileURLWithPath: p)])
                }
            }
            q.start(); shotQuery = q
        } else { shotQuery?.stop(); shotQuery = nil }
    }

    func toggleSearch() {
        guard TabPrefs.isOn(.search) else { return }
        if m.phase == .expanded && m.tab == .search { collapse() } else { expand(.search) }
    }

    // MARK: ratón (sin permisos: solo posición del cursor)
    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]
        gMon = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in self?.mouse(e) }
        lMon = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] e in self?.mouse(e); return e }
    }

    private func islandRect() -> NSRect {
        guard let s = screen else { return .zero }
        let z = m.size
        return NSRect(x: s.frame.midX - z.width / 2, y: s.frame.maxY - z.height, width: z.width, height: z.height)
    }
    private func triggerRect() -> NSRect {
        guard let s = screen else { return .zero }
        let w = max(m.size.width, m.notchW + 34), h = max(m.size.height, m.notchH) + 3
        return NSRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h + 6)
    }

    private var ignoring = true
    private func setIgnoring(_ v: Bool) { if v != ignoring { ignoring = v; panel.ignoresMouseEvents = v } }

    private func mouse(_ e: NSEvent) {
        guard let scr = screen else { return }
        let p = NSEvent.mouseLocation
        // Camino rápido: cursor lejos del notch y sin arrastre ni isla abierta → no hay nada que calcular (esto se ejecuta en CADA movimiento del ratón)
        if e.type == .mouseMoved, !dragging, m.phase == .idle || m.phase == .compact || m.phase == .hud || m.phase == .peek,
           p.y < scr.frame.maxY - 90 || abs(p.x - scr.frame.midX) > 380 {
            if hoverWork != nil { hoverWork?.cancel(); hoverWork = nil }
            setIgnoring(true)
            return
        }
        switch e.type {
        case .leftMouseDown: dragCount = NSPasteboard(name: .drag).changeCount
        case .leftMouseUp:
            dragging = false; shelfOpenedThisDrag = false; shake.reset()
            if m.phase == .drop { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in if self?.m.phase == .drop { self?.leaveDrop() } } }
        case .leftMouseDragged:
            let pb = NSPasteboard(name: .drag)
            if !dragging, pb.changeCount != dragCount, pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { dragging = true; shake.reset(); shelfOpenedThisDrag = false }
            // como Dropover: agitar el ratón (o llevar Mayús pulsada) mientras se arrastra abre una estantería flotante junto al cursor
            if dragging, !shelfOpenedThisDrag {
                let shaken = Pref.bool("shelfShake") && shake.feed(p.x)
                let shift = Pref.bool("shelfShift") && e.modifierFlags.contains(.shift)
                if shaken || shift { shelfOpenedThisDrag = true; panels.newShelf(near: p) }
            }
            if dragging, Pref.bool("shelf"), m.phase != .drop, m.phase != .expanded, nearNotch(p, 150) { enterDrop() }
            if m.phase == .drop, !nearNotch(p, 240), !islandRect().insetBy(dx: -20, dy: -20).contains(p) { leaveDrop() }
        default: break
        }

        let r = islandRect()
        let over = m.phase != .idle && r.insetBy(dx: -4, dy: -4).contains(p)
        setIgnoring(!(over || m.phase == .expanded && r.insetBy(dx: -14, dy: -14).contains(p) || m.phase == .drop))

        switch m.phase {
        case .expanded:
            if m.tab == .search || (m.tab == .claude && m.claudeTyping && m.claude.phase == .idle) {
                collapseWork?.cancel(); collapseWork = nil
                if e.type == .leftMouseDown, !r.insetBy(dx: -6, dy: -6).contains(p) { collapse() }      // clic fuera = cerrar
            }
            else if r.insetBy(dx: -16, dy: -16).contains(p) || (m.tab == .claude && (m.claude.phase != .idle || m.claudeTyping)) { collapseWork?.cancel(); collapseWork = nil }
            else if collapseWork == nil {
                let w = DispatchWorkItem { [weak self] in self?.collapseWork = nil; self?.collapse() }
                collapseWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: w)
            }
        case .drop: break
        default:
            guard Pref.bool("hoverOpen"), !dragging else { hoverWork?.cancel(); hoverWork = nil; return }
            if triggerRect().contains(p) {
                if hoverWork == nil {
                    let w = DispatchWorkItem { [weak self] in self?.hoverWork = nil; self?.expand(nil) }
                    hoverWork = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, Pref.double("hoverDelay")), execute: w)
                }
            } else { hoverWork?.cancel(); hoverWork = nil }
        }
    }

    private func nearNotch(_ p: NSPoint, _ d: CGFloat) -> Bool {
        guard let s = screen else { return false }
        return abs(p.x - s.frame.midX) < d + m.notchW / 2 && p.y > s.frame.maxY - d
    }
    private func leaveDrop() { withAnimation(close) { m.phase = .idle }; updateBase() }
}
