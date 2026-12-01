import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: agitar el ratón
/// Detecta «agitar» el ratón mientras se arrastra un archivo (como Dropover): varios cambios de dirección rápidos.
final class ShakeDetector {
    private var lastX: CGFloat = 0, lastTurnX: CGFloat = 0
    private var dir = 0
    private var turns: [TimeInterval] = []
    private var cooldown: TimeInterval = 0

    func reset() { dir = 0; turns.removeAll() }
    func feed(_ x: CGFloat, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        defer { lastX = x }
        if dir == 0 { dir = x >= lastX ? 1 : -1; lastTurnX = x; return false }
        let d = x - lastX
        guard abs(d) > 1 else { return false }
        let nd = d > 0 ? 1 : -1
        if nd != dir {
            if abs(x - lastTurnX) > 28 {                       // el vaivén tiene que ser de verdad, no un temblor
                turns.append(now); dir = nd; lastTurnX = x
                turns.removeAll { now - $0 > 0.8 }
                if turns.count >= 4 && now > cooldown { turns.removeAll(); cooldown = now + 1.2; return true }
            }
        }
        return false
    }
}

// MARK: ventanas
final class ShelfWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Todas las estanterías flotantes abiertas (puede haber varias a la vez, cada una con lo suyo).
final class ShelfPanels {
    private var open: [UUID: (shelf: Shelf, win: ShelfWindow)] = [:]
    private var order: [UUID] = []                       // la última es la de delante
    private var closedHistory: [[URL]] = []
    private var hidden = false
    private let size = NSSize(width: 372, height: 312)
    var onChange: () -> Void = {}

    var count: Int { open.count }
    var topShelf: Shelf? { order.last.flatMap { open[$0]?.shelf } }
    var topFrame: NSRect? { order.last.flatMap { open[$0]?.win.frame } }

    /// Nueva estantería junto al cursor (con lo que se esté arrastrando, si se pasa).
    @discardableResult
    func newShelf(near p: NSPoint, items: [URL] = []) -> Shelf {
        let s = Shelf(items: items)
        let w = makeWindow(for: s)
        var o = NSPoint(x: p.x + 80, y: p.y - size.height / 2)            // a un lado del cursor, sin tapar lo que arrastras
        if let sc = NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? NSScreen.main {
            if o.x + size.width > sc.frame.maxX - 8 { o.x = p.x - size.width - 80 }
            o.y = max(sc.frame.minY + 8, min(o.y, sc.frame.maxY - size.height - 34))
        }
        o.x += CGFloat(open.count % 4) * 22; o.y -= CGFloat(open.count % 4) * 22            // varias a la vez: escalonadas
        w.setFrameOrigin(o)
        open[s.id] = (s, w); order.append(s.id)
        hidden = false
        w.alphaValue = 0; w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { c in c.duration = 0.18; w.animator().alphaValue = 1 }
        onChange()
        return s
    }

    func close(_ s: Shelf) {
        guard let e = open[s.id] else { return }
        if !s.items.isEmpty { closedHistory.append(s.items); if closedHistory.count > 8 { closedHistory.removeFirst() } }
        open[s.id] = nil; order.removeAll { $0 == s.id }
        NSAnimationContext.runAnimationGroup({ c in c.duration = 0.14; e.win.animator().alphaValue = 0 }) { e.win.orderOut(nil) }
        onChange()
    }
    func closeAll() { for (_, e) in open { close(e.shelf) } }

    /// ⌥⇧R: reabre la última estantería cerrada.
    func reopenLast(near p: NSPoint) {
        guard let items = closedHistory.popLast() else { return }
        newShelf(near: p, items: items.filter { FileManager.default.fileExists(atPath: $0.path) })
    }
    /// ⌥⇧S: pasa a la siguiente estantería (la trae delante).
    func cycle() {
        guard order.count > 1, let first = order.first, let e = open[first] else { order.first.flatMap { open[$0]?.win.orderFrontRegardless() }; return }
        order.removeFirst(); order.append(first); e.win.orderFrontRegardless(); e.win.makeKey()
    }
    /// ⌥⇧D: oculta o muestra todas.
    func toggleHidden() {
        hidden.toggle()
        for (_, e) in open { if hidden { e.win.orderOut(nil) } else { e.win.orderFrontRegardless() } }
    }
    /// Estantería que contiene el cursor, si lo hay (para añadir ahí lo soltado).
    func shelf(at p: NSPoint) -> Shelf? {
        for id in order.reversed() { if let e = open[id], e.win.isVisible, e.win.frame.contains(p) { return e.shelf } }
        return nil
    }

    private func makeWindow(for s: Shelf) -> ShelfWindow {
        let w = ShelfWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
        w.level = .floating                                          // se queda encima de todo, como en Dropover
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        w.hidesOnDeactivate = false
        w.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: FloatingShelfView(shelf: s, close: { [weak self] in self?.close(s) }, closeAll: { [weak self] in self?.closeAll() }))
        host.safeAreaRegions = []
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        w.setContentSize(NSSize(width: 372, height: max(250, host.fittingSize.height)))      // la ventana mide lo que mide su contenido
        return w
    }
}

// MARK: vista de la estantería flotante
struct FloatingShelfView: View {
    @ObservedObject var shelf: Shelf
    var close: () -> Void
    var closeAll: () -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill").foregroundStyle(.white.opacity(0.8))
                Text(shelf.message ?? shelf.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(shelf.message == nil ? Color.white : Color.green).lineLimit(1)
                Spacer()
                if !shelf.items.isEmpty { Button("Vaciar") { shelf.clear() }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)) }
                Button { close() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.55)) }.buttonStyle(.plain)
                    .keyboardShortcut("w", modifiers: .command).help("Cerrar (⌘W)")
            }
            ItemsArea(shelf: shelf, targeted: targeted)
            InstantActions(shelf: shelf)
        }
        .padding(14)
        .frame(width: 372)
        .background(GlassCard(radius: 26))
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.2), value: targeted)
        .animation(.easeInOut(duration: 0.2), value: shelf.message)
        .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: $targeted) { providers in
            if UserDefaults.standard.bool(forKey: "debug") { try? "drop: \(providers.count) proveedores, tipos: \(providers.flatMap { $0.registeredTypeIdentifiers })".write(toFile: "/tmp/isla_drop.txt", atomically: true, encoding: .utf8) }
            ShelfIngest.load(providers) { shelf.add($0) }
            return true
        }
        .focusable()
        .onKeyPress(.space) { Shelf.quickLook(shelf.selected.map { [$0] } ?? shelf.items); return .handled }
        .onKeyPress(.delete) { if let s = shelf.selected { shelf.remove(s) } else { shelf.clear() }; return .handled }
        .background(Group {
            Button("") { ShelfIngest.fromPasteboard().isEmpty ? () : shelf.add(ShelfIngest.fromPasteboard()) }.keyboardShortcut("v", modifiers: .command)
            Button("") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects(shelf.items as [NSURL]) }.keyboardShortcut("c", modifiers: .command)
            Button("") { closeAll() }.keyboardShortcut("w", modifiers: [.control, .option])
        }.opacity(0).frame(width: 0, height: 0))
    }
}

/// Fondo de cristal (el mismo estilo que la isla).
struct GlassCard: View {
    var radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            VisualEffect(material: .hudWindow)
            Color.black.opacity(0.28)
            LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5))
            Color.clear.glassEffect(.regular, in: shape)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 1))
    }
}

struct ItemsArea: View {
    @ObservedObject var shelf: Shelf
    var targeted: Bool
    var body: some View {
        ZStack {
            if shelf.items.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.55))
                    Text("Suelta aquí los archivos").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    Text("No se mueven: se guardan para luego").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                }
            } else {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(shelf.items, id: \.self) { ShelfTile(shelf: shelf, url: $0) } }.padding(.vertical, 2)
                    }
                    if shelf.items.count > 1 { MultiDragHandle(urls: shelf.items).frame(width: 64, height: 92) }
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: 106)
        .padding(.horizontal, shelf.items.isEmpty ? 0 : 6)
        .background(.white.opacity(targeted ? 0.22 : 0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.7 : 0.18), style: StrokeStyle(lineWidth: 1.4, dash: shelf.items.isEmpty ? [6, 5] : [])))
    }
}

struct ShelfTile: View {
    @ObservedObject var shelf: Shelf
    var url: URL
    var body: some View {
        let sel = shelf.selected == url
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 44, height: 44)
            Text(url.lastPathComponent).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.92)).lineLimit(2).multilineTextAlignment(.center).frame(width: 66)
        }
        .frame(width: 76, height: 92)
        .background(sel ? Color.white.opacity(0.26) : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(sel ? 0.7 : 0), lineWidth: 1.2))
        .overlay(TileInteraction(shelf: shelf, url: url))                    // clic, doble clic, arrastrar fuera y menú (AppKit: detecta cuándo se suelta)
        .overlay(alignment: .topTrailing) {
            Button { shelf.remove(url) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)) }.buttonStyle(.plain).offset(x: -3, y: 3)
        }
        .help(url.path)
    }
}

/// Un archivo de la estantería: clic = seleccionar, doble clic = abrir, arrastrar = sacarlo (al soltarlo en otro sitio sale de la estantería).
struct TileInteraction: NSViewRepresentable {
    var shelf: Shelf
    var url: URL
    func makeNSView(context: Context) -> TileView { TileView() }
    func updateNSView(_ v: TileView, context: Context) { v.shelf = shelf; v.url = url }
}
final class TileView: NSView, NSDraggingSource {
    var shelf: Shelf?
    var url: URL?
    private var downEvent: NSEvent?
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }          // si no, la ventana (movible por el fondo) se lleva el clic y el arrastre del archivo no empieza
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        downEvent = e
        guard let u = url else { return }
        shelf?.selected = u
        if e.clickCount == 2 { NSWorkspace.shared.open(u) }
        window?.makeKey()
    }
    override func mouseDragged(with e: NSEvent) {
        guard let u = url, let d = downEvent, hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) > 4 else { return }
        downEvent = nil
        let it = NSDraggingItem(pasteboardWriter: u as NSURL)
        it.setDraggingFrame(NSRect(x: 0, y: 0, width: 44, height: 44), contents: NSWorkspace.shared.icon(forFile: u.path))
        beginDraggingSession(with: [it], event: e, source: self)
    }
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { c == .outsideApplication ? [.copy, .move, .link] : [.copy, .move] }
    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        // soltado con éxito en otro sitio = ya no hace falta en la estantería (como en Dropover)
        if operation != [], let u = url { DispatchQueue.main.async { self.shelf?.remove(u) } }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let u = url else { return nil }
        let m = NSMenu()
        func add(_ t: String, _ f: @escaping () -> Void) { let i = BlockItem(title: t, block: f); m.addItem(i) }
        add("Quick Look") { Shelf.quickLook([u]) }
        add("Abrir") { NSWorkspace.shared.open(u) }
        add("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
        add("Cambiar nombre de archivo…") { [weak self] in self?.shelf?.rename(u) }
        m.addItem(.separator())
        add("Quitar de la estantería") { [weak self] in self?.shelf?.remove(u) }
        return m
    }
}
final class BlockItem: NSMenuItem {
    private let block: () -> Void
    init(title: String, block: @escaping () -> Void) { self.block = block; super.init(title: title, action: #selector(run), keyEquivalent: ""); target = self }
    required init(coder: NSCoder) { fatalError() }
    @objc func run() { block() }
}

// MARK: acciones instantáneas
/// Iconos de acción: se pulsan (actúan sobre la estantería) o se les ARRASTRA archivos encima (actúan al instante, sin guardarlos).
struct InstantActions: View {
    @ObservedObject var shelf: Shelf
    @ObservedObject private var dest = Destinations.shared
    @AppStorage("shelfCopy") private var copyMode = false
    @State private var hover: String?

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                chip("airdrop", "AirDrop", "airplayaudio") { Shelf.airDrop($0) }
                chip("mail", "Mail", "envelope.fill") { Shelf.mail($0) }
                chip("msg", "Mensajes", "message.fill") { Shelf.messages($0) }
                ShareButton(shelf: shelf)
                Spacer(minLength: 0)
                Menu {
                    Button("A la carpeta abierta en Finder") { shelf.transferToFinderFolder(copy: copyMode) }
                    Button("Elegir carpeta…") { shelf.chooseFolderAndTransfer(copy: copyMode) }
                    Divider()
                    Toggle("Copiar en vez de mover", isOn: $copyMode)
                } label: { Label(copyMode ? "Copiar" : "Mover", systemImage: "folder.badge.plus").font(.system(size: 12, weight: .semibold)) }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 10).padding(.vertical, 5).background(.white.opacity(0.16), in: Capsule())
                .disabled(shelf.items.isEmpty)
            }
            HStack(spacing: 6) {
                ForEach(folders(), id: \.1) { name, url in folderChip(name, url) }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }

    private func folders() -> [(String, URL)] {
        var l = Destinations.fixed
        for r in dest.recents where !l.contains(where: { $0.1 == r }) { l.append((r.lastPathComponent, r)) }
        return Array(l.prefix(5))
    }

    private func chip(_ id: String, _ title: String, _ icon: String, _ act: @escaping ([URL]) -> Void) -> some View {
        Button { act(shelf.items) } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 28)
                .background(hover == id ? Color.white.opacity(0.34) : Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain).disabled(shelf.items.isEmpty).opacity(shelf.items.isEmpty ? 0.5 : 1).help(title)
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { hover == id }, set: { hover = $0 ? id : (hover == id ? nil : hover) })) { providers in
            ShelfIngest.load(providers) { act($0) }; return true
        }
    }
    private func folderChip(_ name: String, _ url: URL) -> some View {
        let id = "f:" + url.path
        return Button { shelf.transfer(to: url, copy: copyMode) } label: {
            Label(name, systemImage: "folder.fill").font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 9).frame(height: 26)
                .background(hover == id ? Color.white.opacity(0.34) : Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain).help(copyMode ? "Copiar aquí (o suelta archivos encima)" : "Mover aquí (o suelta archivos encima)")
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { hover == id }, set: { hover = $0 ? id : (hover == id ? nil : hover) })) { providers in
            ShelfIngest.load(providers) { urls in
                let copy = copyMode != NSEvent.modifierFlags.contains(.option)           // ⌥ invierte mover/copiar
                shelf.transfer(urls, to: url, copy: copy)
            }
            return true
        }
    }
}

struct ShareButton: NSViewRepresentable {
    var shelf: Shelf
    func makeNSView(context: Context) -> NSButton {
        let b = NSButton(title: "", image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Compartir")!, target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        b.bezelStyle = .inline; b.isBordered = false; b.contentTintColor = .white
        return b
    }
    func updateNSView(_ b: NSButton, context: Context) { context.coordinator.shelf = shelf; b.isEnabled = !shelf.items.isEmpty }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject {
        var shelf: Shelf?
        @objc func tap(_ b: NSButton) { if let s = shelf { Shelf.picker(s.items, from: b) } }
    }
}

// MARK: arrastrar todo
struct MultiDragHandle: NSViewRepresentable {
    var urls: [URL]
    func makeNSView(context: Context) -> MultiDragView { MultiDragView() }
    func updateNSView(_ v: MultiDragView, context: Context) { v.urls = urls }
}
final class MultiDragView: NSView, NSDraggingSource {
    var urls: [URL] = []
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13)
        NSColor.white.withAlphaComponent(0.16).setFill(); p.fill()
        let s = NSAttributedString(string: "↗\nTodo", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: { let ps = NSMutableParagraphStyle(); ps.alignment = .center; return ps }()])
        let sz = s.size(); s.draw(in: NSRect(x: 0, y: (bounds.height - sz.height) / 2, width: bounds.width, height: sz.height))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        let items = urls.map { u -> NSDraggingItem in
            let it = NSDraggingItem(pasteboardWriter: u as NSURL)
            it.setDraggingFrame(NSRect(x: 0, y: 0, width: 40, height: 40), contents: NSWorkspace.shared.icon(forFile: u.path))
            return it
        }
        beginDraggingSession(with: items, event: event, source: self)
    }
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { [.copy, .move] }
}
