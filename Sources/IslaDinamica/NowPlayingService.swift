import AppKit
import SwiftUI
import CoreImage

/// «Reproduciendo ahora» de cualquier app (Música, Spotify, Safari, Chrome, YouTube…) vía MediaRemote.
/// macOS 15.4+ solo entrega esos datos a procesos de Apple: el puente se ejecuta dentro de /usr/bin/perl (ver Adapter/).
private let ci_ctx = CIContext()

final class NowPlayingService: ObservableObject {
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: NSImage?
    @Published var playing = false
    @Published var duration: Double = 0
    @Published var accent: Color = .white
    @Published var backdrop: NSImage?       // la portada ya desenfocada y saturada, lista para el modo «Reflejo»
    @Published var artVersion = 0           // sube cada vez que cambia la portada (para los fundidos)
    private static let ci = CIContext()

    var onTrackChange: (() -> Void)?
    var onPlayState: ((Bool) -> Void)?
    var onSession: (() -> Void)?                 // empieza/termina la sesión (para mostrar u ocultar el notch)

    private var lastMetaAt = Date.distantPast    // última vez que el reproductor dio título/duración
    private var pausedSince: Date?
    private var pendingPause: DispatchWorkItem?
    private var holdUntil = Date.distantPast     // tras tocar play/pausa aquí se ignoran avisos contradictorios
    private var watchdog: Timer?
    private var artClear: DispatchWorkItem?
    private var lastArtHash = 0

    private var baseElapsed: Double = 0
    private var baseTS: Double = 0
    private var rate: Double = 1
    private var proc: Process?
    private var buffer = Data()
    private var stopping = false

    var hasTrack: Bool { !title.isEmpty || duration > 0 }
    /// La canción sigue «viva» (sonando o en pausa esperando): el notch la mantiene hasta 10 min en pausa.
    var sessionVisible: Bool { hasTrack && (playing || Date().timeIntervalSince(pausedSince ?? Date()) < 600) }
    var elapsed: Double {
        let e = playing ? baseElapsed + (Date().timeIntervalSince1970 - baseTS) * rate : baseElapsed
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }

    // MARK: puente
    private func resource(_ name: String, _ ext: String) -> String? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u.path }
        // desarrollo (swift run): carpeta Adapter/ indicada con ISLA_ADAPTER_DIR
        if let d = ProcessInfo.processInfo.environment["ISLA_ADAPTER_DIR"] { let f = d + "/\(name).\(ext)"; if FileManager.default.fileExists(atPath: f) { return f } }
        return nil
    }

    func start() {
        stopping = false
        if watchdog == nil {
            watchdog = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.checkSession() }
            watchdog?.tolerance = 10
        }
        guard proc == nil, let lib = resource("libisla_mr", "dylib"), let script = resource("stream", "pl") else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script, lib, "isla_stream"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            self?.ingest(d)
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard let self, !self.stopping else { return }
                self.proc = nil; self.start()
            }
        }
        do { try p.run(); proc = p } catch { proc = nil }
    }

    func stop() {
        stopping = true
        proc?.terminationHandler = nil
        proc?.terminate()
        proc = nil
    }

    private func ingest(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            var art: NSImage?
            var artChanged = false
            if let b64 = obj["art"] as? String, !b64.isEmpty {
                let h = b64.hashValue
                if h != lastArtHash, let data = Data(base64Encoded: b64) { lastArtHash = h; art = NSImage(data: data); artChanged = art != nil }   // la misma carátula no se vuelve a procesar
            }
            let accentColor = art.flatMap { Self.dominantColor($0) }
            let back = art.flatMap { Self.makeBackdrop($0) }
            DispatchQueue.main.async { self.apply(obj, art: art, backdrop: back, artChanged: artChanged, accent: accentColor) }
        }
    }

    private func apply(_ o: [String: Any], art: NSImage?, backdrop back: NSImage?, artChanged: Bool, accent a: Color?) {
        let t = o["title"] as? String ?? "", ar = o["artist"] as? String ?? "", al = o["album"] as? String ?? ""
        let du = (o["duration"] as? NSNumber)?.doubleValue ?? 0
        let rate = (o["rate"] as? NSNumber)?.doubleValue ?? 0
        let rawPlaying = ((o["playing"] as? NSNumber)?.boolValue ?? false) || rate > 0
        let hasMeta = !t.isEmpty || du > 0
        var trackChanged = false

        // Un aviso sin título ni duración (pausa de algunos reproductores, parpadeo de Chrome/Spotify) NO borra la canción.
        if hasMeta {
            lastMetaAt = Date()
            if !t.isEmpty, t != title || ar != artist { trackChanged = true }
            if !t.isEmpty { if t != title { title = t }; if ar != artist { artist = ar }; if al != album { album = al } }
            if du > 0 { if du != duration { duration = du } } else if trackChanged { duration = 0 }
            if o["elapsed"] != nil {
                baseElapsed = (o["elapsed"] as? NSNumber)?.doubleValue ?? 0
                baseTS = (o["ts"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
                self.rate = rate
            }
        }
        // Carátula nueva: se cambia con transición. Si cambia la canción y la carátula no llega en 2,5 s, se quita la anterior.
        if trackChanged {
            artClear?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.backdrop = nil; self.artVersion += 1; self.lastArtHash = 0
                withAnimation(.easeInOut(duration: 0.8)) { self.artwork = nil; self.accent = .white }
            }
            artClear = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
        }
        if artChanged, let art {
            artClear?.cancel(); artClear = nil
            backdrop = back; artVersion += 1
            withAnimation(.easeInOut(duration: 1.0)) { artwork = art; if let a { accent = a } }     // el color cambia con transición, no de golpe
        }

        // Estado de reproducción con antirrebote: una sola lectura «parado» no pausa la isla.
        if Date() >= holdUntil {
            if rawPlaying { pendingPause?.cancel(); pendingPause = nil; setPlaying(true) }
            else if playing, pendingPause == nil {
                let w = DispatchWorkItem { [weak self] in self?.pendingPause = nil; self?.setPlaying(false) }
                pendingPause = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: w)
            }
        }
        if trackChanged && rawPlaying { onTrackChange?() }
        if hasMeta && !sessionWasVisible { onSession?() }
        sessionWasVisible = hasTrack
    }
    private var sessionWasVisible = false

    private func setPlaying(_ v: Bool) {
        guard v != playing else { return }
        if !v { baseElapsed = elapsed; baseTS = Date().timeIntervalSince1970; pausedSince = Date() } else { pausedSince = nil }
        playing = v
        onPlayState?(v)
    }

    /// Si el reproductor se cierra, deja de mandar datos: pasado minuto y medio sin metadatos y en pausa, se olvida la canción.
    private func checkSession() {
        if hasTrack, !playing, Date().timeIntervalSince(lastMetaAt) > 90 { clear() }
        else if hasTrack, !playing, let p = pausedSince, Date().timeIntervalSince(p) > 600 { onSession?() }   // oculta el notch, la canción sigue al pasar el cursor
    }
    private func clear() {
        title = ""; artist = ""; album = ""; artwork = nil; duration = 0; baseElapsed = 0; accent = .white; pausedSince = nil
        sessionWasVisible = false
        onSession?()
    }

    static func dominantColor(_ img: NSImage) -> Color? {
        guard let tiff = img.tiffRepresentation, let ci = CIImage(data: tiff) else { return nil }
        let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)])
        guard let out = f?.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        Self.ci.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        var c = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        // se aclara/satura para que se vea bien sobre negro
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0
        c.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &al)
        c = NSColor(hue: h, saturation: min(1, s * 1.15), brightness: max(0.8, b), alpha: 1)
        return Color(nsColor: c)
    }

    /// Portada reducida a 48 px, desenfocada y con más color: se pinta de fondo en el modo «Reflejo» sin gastar nada por fotograma.
    static func makeBackdrop(_ img: NSImage) -> NSImage? {
        guard let tiff = img.tiffRepresentation, var ci = CIImage(data: tiff) else { return nil }
        let e = ci.extent
        let k = 48 / max(e.width, e.height)
        ci = ci.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: ci.clampedToExtent(), kCIInputRadiusKey: 6])?.outputImage?.cropped(to: ci.extent)
        let col = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: blur ?? ci, kCIInputSaturationKey: 1.5, kCIInputBrightnessKey: -0.12, kCIInputContrastKey: 1.05])?.outputImage
        guard let out = col, let cg = ci_ctx.createCGImage(out, from: ci.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    // MARK: órdenes
    func togglePlay() {
        holdUntil = Date().addingTimeInterval(0.8)
        pendingPause?.cancel(); pendingPause = nil
        if playing { setPlaying(false) } else { baseTS = Date().timeIntervalSince1970; setPlaying(true) }
        cmd(2)
    }
    func next() { cmd(4) }
    func previous() { cmd(5) }
    func seek(to sec: Double) {
        baseElapsed = sec; baseTS = Date().timeIntervalSince1970
        run(env: ["ISLA_SEEK": String(sec)])
    }
    private func cmd(_ n: Int) { run(env: ["ISLA_CMD": String(n)]) }
    private func run(env: [String: String]) {
        guard let lib = resource("libisla_mr", "dylib"), let script = resource("stream", "pl") else { return }
        DispatchQueue.global(qos: .userInteractive).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [script, lib, "isla_cmd"]
            p.environment = env
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
        }
    }
}
