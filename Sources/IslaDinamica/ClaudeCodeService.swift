import AppKit
import SwiftUI

/// Claude Code en vivo: lee los eventos que escriben los hooks (scripts/isla_claude_evento.sh) y mantiene el estado de cada sesión:
/// trabajando (con cronómetro), esperando permiso, o terminada.
final class ClaudeCodeService: ObservableObject {
    enum State { case working, waiting, done }
    struct Session: Identifiable, Equatable {
        let id: String
        var project: String
        var state: State
        var tool: String
        var message: String
        var start: Date
        var updated: Date
        var finished: Date?
    }

    @Published var sessions: [Session] = []
    var onWaiting: ((Session) -> Void)?
    var onDone: ((Session) -> Void)?
    var onChange: (() -> Void)?

    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Isla/claude-events", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var source: DispatchSourceFileSystemObject?
    private var seen: [String: Double] = [:]          // sesión → última marca de tiempo leída
    private var tick: Timer?

    var working: [Session] { sessions.filter { $0.state == .working } }
    var waiting: [Session] { sessions.filter { $0.state == .waiting } }
    var active: Bool { !working.isEmpty || !waiting.isEmpty }

    func start() {
        reload(initial: true)
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
        s.setEventHandler { [weak self] in self?.reload(initial: false) }
        s.setCancelHandler { close(fd) }
        s.resume(); source = s
        // limpieza de sesiones que dejaron de dar señales (Claude cerrado a la fuerza) y refresco del cronómetro
        tick = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.prune() }
        tick?.tolerance = 8
    }

    private func reload(initial: Bool) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "json" }) else { return }
        var present = Set<String>()
        var changed = false
        for f in files {
            guard let data = try? Data(contentsOf: f), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = o["s"] as? String, let ev = o["ev"] as? String else { continue }
            let ts = (o["ts"] as? Double) ?? Date().timeIntervalSince1970
            present.insert(id)
            if let last = seen[id], last >= ts, !initial { continue }
            // al arrancar Isla, los eventos viejos (>10 min) no cuentan como actividad en vivo
            if initial && Date().timeIntervalSince1970 - ts > 600 { seen[id] = ts; continue }
            seen[id] = ts
            apply(id: id, ev: ev, cwd: o["cwd"] as? String ?? "", tool: o["tool"] as? String ?? "", msg: o["msg"] as? String ?? "", ts: Date(timeIntervalSince1970: ts), silent: initial)
            changed = true
        }
        // archivos borrados = sesión terminada (SessionEnd)
        let gone = sessions.filter { !present.contains($0.id) }.map(\.id)
        if !gone.isEmpty { sessions.removeAll { gone.contains($0.id) }; gone.forEach { seen[$0] = nil }; changed = true }
        if changed { onChange?() }
    }

    private func apply(id: String, ev: String, cwd: String, tool: String, msg: String, ts: Date, silent: Bool) {
        let project = cwd.isEmpty ? "Claude Code" : (cwd as NSString).lastPathComponent
        let i = sessions.firstIndex { $0.id == id }
        var s = i.map { sessions[$0] } ?? Session(id: id, project: project, state: .working, tool: "", message: "", start: ts, updated: ts, finished: nil)
        s.project = project; s.updated = ts
        switch ev {
        case "UserPromptSubmit":
            s.state = .working; s.start = ts; s.tool = ""; s.message = ""; s.finished = nil
        case "PreToolUse", "PostToolUse":
            if s.state == .done { s.start = ts; s.finished = nil }
            if s.state != .waiting || ev == "PostToolUse" { s.state = .working }       // tras responder al permiso vuelve a «trabajando»
            if ev == "PreToolUse" { s.tool = tool }
        case "Notification":
            let m = msg.lowercased()
            if m.contains("permission") || m.contains("permiso") || m.contains("approve") { s.state = .waiting; s.message = msg; if !silent { onWaiting?(s) } }
            else if s.state == .working { /* «esperando tu entrada»: lo gestiona Stop */ }
        case "Stop", "SubagentStop":
            if ev == "Stop" {
                let was = s.state
                s.state = .done; s.finished = ts; s.tool = ""; s.message = ""
                if !silent && was != .done { onDone?(s) }
            }
        default: break
        }
        if let i { sessions[i] = s } else { sessions.append(s) }
        sessions.sort { $0.updated > $1.updated }
    }

    private func prune() {
        let now = Date()
        let before = sessions.count
        sessions.removeAll { s in
            switch s.state {
            case .working: return now.timeIntervalSince(s.updated) > 25 * 60            // 25 min sin señales: ya no está trabajando
            case .waiting: return now.timeIntervalSince(s.updated) > 6 * 3600
            case .done: return now.timeIntervalSince(s.finished ?? s.updated) > 3600
            }
        }
        if sessions.count != before { onChange?() }
        objectWillChange.send()
    }

    static func openVSCode() {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.VSCode").first { app.activate(options: [.activateAllWindows]) }
        else if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
    }
    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)); return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
