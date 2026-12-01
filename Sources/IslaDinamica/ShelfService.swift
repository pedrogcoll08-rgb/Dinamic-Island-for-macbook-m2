import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Carpetas de destino recientes (compartidas por todas las estanterías).
final class Destinations: ObservableObject {
    static let shared = Destinations()
    @Published var recents: [URL] = []
    private let key = "shelfRecents"
    private init() {
        let rec = UserDefaults.standard.stringArray(forKey: key) ?? []
        recents = rec.map { URL(fileURLWithPath: $0) }.filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.path, isDirectory: &d) && d.boolValue }
    }
    func remember(_ dir: URL) {
        recents.removeAll { $0 == dir }
        recents.insert(dir, at: 0)
        if recents.count > 5 { recents = Array(recents.prefix(5)) }
        UserDefaults.standard.set(recents.map(\.path), forKey: key)
    }
    static var fixed: [(String, URL)] {
        let fm = FileManager.default
        return [("Escritorio", .desktopDirectory), ("Descargas", .downloadsDirectory), ("Documentos", .documentDirectory)]
            .compactMap { n, d in fm.urls(for: d, in: .userDomainMask).first.map { (n, $0) } }
    }
}

/// UNA estantería (como las de Dropover): guarda REFERENCIAS a los archivos, no los mueve ni los copia al soltarlos.
/// El archivo solo se mueve de verdad al arrastrarlo fuera, o con las acciones («Mover a…», carpetas, AirDrop…).
final class Shelf: ObservableObject, Identifiable {
    let id = UUID()
    @Published var items: [URL] = []
    @Published var selected: URL?
    @Published var message: String?
    private var messageWork: DispatchWorkItem?
    private var persistKey: String?

    init(items: [URL] = [], persistKey: String? = nil) {
        self.persistKey = persistKey
        if let k = persistKey {
            let saved = UserDefaults.standard.stringArray(forKey: k) ?? []
            self.items = saved.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        } else { self.items = items }
    }

    /// Nombre «inteligente» según lo que contiene.
    var name: String {
        guard !items.isEmpty else { return "Estantería" }
        let ts = items.map { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? nil }
        let n = items.count
        if n == 1 { return items[0].lastPathComponent }
        if ts.allSatisfy({ $0?.conforms(to: .image) == true }) { return "\(n) imágenes" }
        if ts.allSatisfy({ $0?.conforms(to: .pdf) == true }) { return "\(n) PDF" }
        if ts.allSatisfy({ $0?.conforms(to: .movie) == true }) { return "\(n) vídeos" }
        if ts.allSatisfy({ $0?.conforms(to: .folder) == true }) { return "\(n) carpetas" }
        return "\(n) archivos"
    }

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) { items.append(u) }
        if items.count > 80 { items = Array(items.prefix(80)) }
        save()
    }
    func remove(_ u: URL) { items.removeAll { $0 == u }; if selected == u { selected = nil }; save() }
    func clear() { items.removeAll(); selected = nil; save() }
    func move(_ u: URL, before target: URL) {      // reordenar
        guard let a = items.firstIndex(of: u), let b = items.firstIndex(of: target), a != b else { return }
        items.remove(at: a); items.insert(u, at: items.firstIndex(of: target) ?? b); save()
    }
    private func save() { if let k = persistKey { UserDefaults.standard.set(items.map(\.path), forKey: k) } }

    func say(_ t: String) {
        DispatchQueue.main.async {
            self.message = t
            self.messageWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.message = nil }
            self.messageWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: w)
        }
    }

    // MARK: mover / copiar (lo que permite mover sin tener dos carpetas abiertas)
    /// Mueve (o copia) `urls` (por defecto, todo lo de la estantería) a `dir`. Si ya existe uno igual, añade « 2», « 3»…
    @discardableResult
    func transfer(_ urls: [URL]? = nil, to dir: URL, copy: Bool) -> Int {
        let list = urls ?? items
        let fm = FileManager.default
        var done = 0, failed = 0
        for u in list {
            var dest = dir.appendingPathComponent(u.lastPathComponent)
            if dest.path == u.path { continue }
            if fm.fileExists(atPath: dest.path) {
                let base = u.deletingPathExtension().lastPathComponent, ext = u.pathExtension
                var n = 2
                repeat { dest = dir.appendingPathComponent(base + " \(n)" + (ext.isEmpty ? "" : "." + ext)); n += 1 } while fm.fileExists(atPath: dest.path)
            }
            do { if copy { try fm.copyItem(at: u, to: dest) } else { try fm.moveItem(at: u, to: dest) }; done += 1 } catch { failed += 1 }
        }
        if done > 0 {
            if !copy { items.removeAll { !fm.fileExists(atPath: $0.path) }; save() }
            Destinations.shared.remember(dir)
        }
        let verbo = copy ? "Copiado" : "Movido"
        say(failed == 0 ? "\(verbo)\(done == 1 ? "" : "s") \(done) a «\(dir.lastPathComponent)»" : "\(done) hechos, \(failed) con error")
        return done
    }

    func transferToFinderFolder(copy: Bool) {
        guard let d = Shelf.frontFinderFolder() else { say("No he podido leer la carpeta de Finder"); return }
        transfer(to: d, copy: copy)
    }
    func chooseFolderAndTransfer(copy: Bool) {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = copy ? "Copiar aquí" : "Mover aquí"
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { transfer(to: u, copy: copy) }
    }

    /// Carpeta de la ventana de Finder de delante («a donde estoy mirando», sin arrastrar).
    static func frontFinderFolder() -> URL? {
        let src = """
        tell application "Finder"
            if (count of Finder windows) is 0 then return POSIX path of (path to desktop folder)
            return POSIX path of (target of front Finder window as alias)
        end tell
        """
        var err: NSDictionary?
        guard let r = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue else { return nil }
        return URL(fileURLWithPath: r)
    }

    // MARK: renombrar y vista rápida
    func rename(_ u: URL) {
        let a = NSAlert()
        a.messageText = "Cambiar nombre de archivo"
        a.addButton(withTitle: "Guardar"); a.addButton(withTitle: "Cancelar")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24)); f.stringValue = u.lastPathComponent
        a.accessoryView = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn, !f.stringValue.isEmpty, f.stringValue != u.lastPathComponent else { return }
        let dest = u.deletingLastPathComponent().appendingPathComponent(f.stringValue)
        do {
            try FileManager.default.moveItem(at: u, to: dest)
            if let i = items.firstIndex(of: u) { items[i] = dest }
            if selected == u { selected = dest }
            save()
        } catch { say("No se pudo cambiar el nombre") }
    }
    static func quickLook(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        p.arguments = ["-p"] + urls.map(\.path)
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    // MARK: compartir (acciones instantáneas)
    static func airDrop(_ urls: [URL]) { share("com.apple.share.AirDrop.send", urls) }
    static func mail(_ urls: [URL]) { share("com.apple.share.Mail.compose", urls) }
    static func messages(_ urls: [URL]) { share("com.apple.share.Messages.window", urls) }
    private static func share(_ name: String, _ urls: [URL]) {
        guard !urls.isEmpty, let s = NSSharingService(named: NSSharingService.Name(rawValue: name)) else { return }
        NSApp.activate(ignoringOtherApps: true)
        s.perform(withItems: urls)
    }
    static func picker(_ urls: [URL], from view: NSView) {
        guard !urls.isEmpty else { return }
        NSSharingServicePicker(items: urls).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

/// Lectura de lo que se suelta o se pega (archivos, enlaces, texto, imágenes). Los que no son archivo se guardan en una carpeta temporal.
enum ShelfIngest {
    static let cache: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Isla/clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func stamp() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: Date()) }
    static func saveText(_ s: String) -> URL? {
        let u = cache.appendingPathComponent("Texto \(stamp()).txt")
        return (try? s.write(to: u, atomically: true, encoding: .utf8)) != nil ? u : nil
    }
    static func saveLink(_ url: URL) -> URL? {
        let u = cache.appendingPathComponent((url.host ?? "Enlace") + " \(stamp()).webloc")
        let plist: [String: Any] = ["URL": url.absoluteString]
        guard let d = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0), (try? d.write(to: u)) != nil else { return nil }
        return u
    }
    static func saveImage(_ data: Data) -> URL? {
        guard let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let u = cache.appendingPathComponent("Imagen \(stamp()).png")
        return (try? png.write(to: u)) != nil ? u : nil
    }

    /// Soltar en SwiftUI: archivos, enlaces, texto o imágenes.
    static func load(_ providers: [NSItemProvider], _ done: @escaping ([URL]) -> Void) {
        // Si lo que se arrastra son archivos se leen directamente de la selección del arrastre: SwiftUI, con varios tipos permitidos,
        // trataba un .txt como «texto» y creaba una copia de su contenido en vez de guardar el archivo.
        if let files = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            DispatchQueue.main.async { done(files) }
            return
        }
        var urls: [URL] = []
        let lock = NSLock()
        let g = DispatchGroup()
        func add(_ u: URL?) { if let u { lock.lock(); urls.append(u); lock.unlock() } }
        for p in providers {
            g.enter()
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let d = item as? Data { add(URL(dataRepresentation: d, relativeTo: nil)) } else if let u = item as? URL { add(u) }
                    g.leave()
                }
            } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if let u = item as? URL { add(saveLink(u)) } else if let d = item as? Data, let u = URL(dataRepresentation: d, relativeTo: nil) { add(saveLink(u)) }
                    g.leave()
                }
            } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in if let d { add(saveImage(d)) }; g.leave() }
            } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if let s = item as? String { add(saveText(s)) } else if let d = item as? Data, let s = String(data: d, encoding: .utf8) { add(saveText(s)) }
                    g.leave()
                }
            } else { g.leave() }
        }
        g.notify(queue: .main) { done(urls) }
    }

    /// Contenido actual del portapapeles como archivos de estantería.
    static func fromPasteboard(_ pb: NSPasteboard = .general) -> [URL] {
        var out: [URL] = []
        if let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty { return files }
        if let png = pb.data(forType: .png) ?? pb.data(forType: .tiff), let u = saveImage(png) { out.append(u) }
        if let s = pb.string(forType: .string), !s.isEmpty {
            if let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.hasPrefix("http") == true, let l = saveLink(u) { out.append(l) }
            else if out.isEmpty, let t = saveText(s) { out.append(t) }
        }
        return out
    }
}
