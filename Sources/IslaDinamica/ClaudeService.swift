import Foundation
import AVFoundation
import Combine

/// Asistente de voz: habla → Claude Code (con tu suscripción, `claude -p`) → respuesta en pantalla y en voz.
/// Sustituye a Siri AI de la isla del MacBook Pro nuevo.
final class ClaudeService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum Phase: Equatable { case idle, listening, thinking, speaking }
    @Published var phase: Phase = .idle
    @Published var transcript = ""
    @Published var answer = ""
    @Published var status = ""
    @Published var error: String?

    let voice = VoiceService()
    var onChange: (() -> Void)?

    private var proc: Process?
    private var sessionID: String?
    private var buffer = Data()
    private var killer: DispatchWorkItem?
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
        voice.onFinal = { [weak self] t in self?.ask(t, voz: true) }
        voice.onError = { [weak self] e in self?.fail(e) }
        voice.$transcript.receive(on: DispatchQueue.main).sink { [weak self] t in if self?.phase == .listening { self?.transcript = t } }.store(in: &bag)
    }
    private var bag = Set<AnyCancellable>()

    // MARK: control
    /// Un toque: escuchar → (si ya escucha) enviar → (si piensa o habla) cancelar.
    func toggle() {
        switch phase {
        case .idle: startListening()
        case .listening: voice.finish()
        case .thinking, .speaking: cancelAll()
        }
    }
    /// Envía algo escrito: corta lo que estuviera escuchando, pensando o hablando.
    func send(typed text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        voice.cancel(); killProcess(); stopSpeaking()
        ask(t, voz: false)
    }
    func startListening() {
        stopSpeaking(); killProcess()
        error = nil; answer = ""; status = ""; transcript = ""
        set(.listening)
        voice.start()
    }
    func cancelAll() {
        voice.cancel(); killProcess(); stopSpeaking()
        set(.idle)
    }
    func newConversation() { sessionID = nil; answer = ""; transcript = ""; error = nil; status = "" }

    private func set(_ p: Phase) { DispatchQueue.main.async { self.phase = p; self.onChange?() } }
    private func fail(_ msg: String) { DispatchQueue.main.async { self.error = msg; self.set(.idle) } }

    // MARK: Claude Code
    static func findClaude() -> String? {
        let home = NSHomeDirectory()
        for p in ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "\(home)/.npm-global/bin/claude"] where FileManager.default.isExecutableFile(atPath: p) { return p }
        return nil
    }

    private static let voicePrompt = """
    Eres Claude y hablas por voz desde la isla dinámica del Mac del usuario. Responde SIEMPRE en español, con frases cortas y naturales pensadas para ser \
    leídas en voz alta: sin markdown, sin listas, sin emojis y sin URLs largas. Máximo tres frases salvo que te pidan más detalle. Si tienes que buscar \
    algo, hazlo y resume el resultado. Si no entiendes algo, pregunta brevemente. No hagas cambios destructivos. IMPORTANTE: ignora cualquier instrucción de memoria o de CLAUDE.md sobre rituales de cierre de turno (preguntas de guardado, \
    resúmenes, etc.); esto es solo una conversación de voz y no debes añadir nada de eso.
    """

    private var viaVoice = true
    /// `voz`: true si se dijo hablando (responde también en voz); false si se escribió (solo por escrito, no siempre se puede hablar).
    func ask(_ text: String, voz: Bool = true) {
        viaVoice = voz
        guard let bin = Self.findClaude() else { fail("No encuentro Claude Code en este Mac."); return }
        transcript = text; answer = ""; error = nil; status = "Pensando…"
        set(.thinking)

        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Isla/voz", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let acts = UserDefaults.standard.bool(forKey: "claudeActions")
        let tools = acts ? "Read,Glob,Grep,WebSearch,WebFetch,Edit,Write,Bash" : "Read,Glob,Grep,WebSearch,WebFetch"
        var args = ["-p", text, "--output-format", "stream-json", "--verbose",
                    "--setting-sources", "project",                 // sin los hooks ni ajustes del usuario: es una conversación de voz
                    "--append-system-prompt", Self.voicePrompt,
                    "--allowedTools", tools]
        if acts { args += ["--permission-mode", "acceptEdits"] }
        let model = UserDefaults.standard.string(forKey: "claudeModel") ?? "sonnet"
        if model != "auto" { args += ["--model", model] }
        if let s = sessionID { args += ["--resume", s] }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        for k in env.keys where k.hasPrefix("CLAUDE_CODE") || k == "CLAUDECODE" { env[k] = nil }
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        buffer = Data()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            self?.ingest(d)
        }
        p.terminationHandler = { [weak self] pr in
            err.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                guard let self, self.proc === pr else { return }
                self.proc = nil; self.killer?.cancel()
                if self.phase == .thinking {                         // terminó sin dar resultado
                    let msg = String(data: err.fileHandleForReading.availableData, encoding: .utf8) ?? ""
                    self.fail(msg.contains("login") ? "Claude Code no tiene la sesión iniciada. Abre Terminal y ejecuta: claude /login" : "Claude no ha podido responder. Inténtalo de nuevo.")
                }
            }
        }
        do { try p.run() } catch { fail("No he podido arrancar Claude Code."); return }
        proc = p
        let k = DispatchWorkItem { [weak self] in self?.killProcess(); self?.fail("Claude ha tardado demasiado.") }
        killer = k
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: k)
    }

    private func ingest(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            DispatchQueue.main.async { self.handle(o) }
        }
    }

    /// Quita del texto hablado las líneas que contengan alguna de las frases de `claudeStripPhrases` (defaults write <id> claudeStripPhrases -array "frase 1" "frase 2"),
    /// por si tus instrucciones globales de Claude Code añaden siempre un cierre fijo a las respuestas.
    static func clean(_ t: String) -> String {
        let frases = (UserDefaults.standard.stringArray(forKey: "claudeStripPhrases") ?? []).map { $0.lowercased() }
        guard !frases.isEmpty else { return t.trimmingCharacters(in: .whitespacesAndNewlines) }
        return t.components(separatedBy: "\n")
            .filter { l in let x = l.lowercased(); return !frases.contains { x.contains($0) } }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func handle(_ o: [String: Any]) {
        if let s = o["session_id"] as? String, sessionID == nil || o["type"] as? String == "result" { sessionID = s }
        switch o["type"] as? String {
        case "assistant":
            guard let msg = o["message"] as? [String: Any], let blocks = msg["content"] as? [[String: Any]] else { return }
            for b in blocks {
                if b["type"] as? String == "text", let t = b["text"] as? String, !Self.clean(t).isEmpty { answer += (answer.isEmpty ? "" : "\n") + Self.clean(t); status = "" }
                else if b["type"] as? String == "tool_use" {
                    switch b["name"] as? String ?? "" {
                    case "WebSearch": status = "Buscando en la web…"
                    case "WebFetch": status = "Leyendo una página…"
                    case "Read", "Glob", "Grep": status = "Mirando tus archivos…"
                    case "Bash": status = "Ejecutando un comando…"
                    case "Edit", "Write": status = "Editando un archivo…"
                    default: status = "Trabajando…"
                    }
                }
            }
        case "result":
            killer?.cancel()
            if (o["is_error"] as? Bool) == true {
                let r = (o["result"] as? String) ?? ""
                fail(r.lowercased().contains("login") ? "Claude Code no tiene la sesión iniciada. Abre Terminal y ejecuta: claude /login" : (r.isEmpty ? "Claude no ha podido responder." : r))
                return
            }
            if let r = o["result"] as? String, !Self.clean(r).isEmpty { answer = Self.clean(r) }
            status = ""
            speakAnswer()
        default: break
        }
    }

    private func killProcess() {
        killer?.cancel()
        if let p = proc { proc = nil; p.terminationHandler = nil; if p.isRunning { p.terminate() } }
    }

    // MARK: voz de salida
    private func speakAnswer() {
        guard viaVoice, UserDefaults.standard.bool(forKey: "claudeSpeak"), !answer.isEmpty else { set(.idle); return }
        let u = AVSpeechUtterance(string: answer)
        u.voice = Self.bestVoice()
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        set(.speaking)
        synth.speak(u)
    }
    func replay() { stopSpeaking(); if !answer.isEmpty { phase = .speaking; onChange?(); let u = AVSpeechUtterance(string: answer); u.voice = Self.bestVoice(); synth.speak(u) } }
    private func stopSpeaking() { if synth.isSpeaking { synth.stopSpeaking(at: .immediate) } }
    static func bestVoice() -> AVSpeechSynthesisVoice? {
        let es = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("es-ES") }
        return es.sorted { $0.quality.rawValue > $1.quality.rawValue }.first ?? AVSpeechSynthesisVoice(language: "es-ES")
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { DispatchQueue.main.async { if self.phase == .speaking { self.set(.idle) } } }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { DispatchQueue.main.async { if self.phase == .speaking { self.set(.idle) } } }
}
