import Foundation
import SwiftUI

/// Clases (OPCIONAL): exámenes y tareas desde TU propio servidor, con cuenta atrás y aviso si se cae la sesión.
/// Se configura con ~/.config/isla/clases.json  →  {"url": "https://tu-servidor/api/tareas", "key": "tu-clave"}
/// (la clave se manda en la cabecera X-Aula-Key). Respuesta esperada: {"examenes":[{id,nombre,fecha:"AAAA-MM-DD"}], "tareas":[{uid,titulo,curso,fin(ISO8601),hecha}], "sesiones":{"moodle":bool,"classroom":bool}}.
/// Sin ese fichero la función no hace nada.
final class ClassesService: ObservableObject {
    struct Exam: Identifiable { let id: String; let name: String; let date: Date; var days: Int { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: date)).day ?? 0 } }
    struct Task: Identifiable { let id: String; let title: String; let course: String; let due: Date }
    @Published var exams: [Exam] = []
    @Published var tasks: [Task] = []
    @Published var sessionsDown: [String] = []
    @Published var loaded = false
    @Published var error: String?
    var onAlert: ((IslandModel.Transient) -> Void)?
    private var timer: Timer?
    @Published var configured = false
    private var url: URL?
    private var apiKey = ""

    func start() {
        guard loadConfig() else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1200, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 120
    }

    /// Lee ~/.config/isla/clases.json (url y key). Devuelve false si no existe.
    func loadConfig() -> Bool {
        let f = NSHomeDirectory() + "/.config/isla/clases.json"
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: f)), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let u = (o["url"] as? String).flatMap(URL.init(string:)) else { configured = false; return false }
        url = u; apiKey = (o["key"] as? String) ?? ""; configured = true
        return true
    }

    func refresh() {
        guard loadConfig(), let url else { error = "Sin configurar: crea ~/.config/isla/clases.json"; return }
        var r = URLRequest(url: url, timeoutInterval: 15)
        if !apiKey.isEmpty { r.setValue(apiKey, forHTTPHeaderField: "X-Aula-Key") }
        URLSession.shared.dataTask(with: r) { [weak self] data, _, err in
            guard let self else { return }
            guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { self.error = err == nil ? "Respuesta no válida" : "Sin conexión con el servidor" }; return
            }
            let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let iso2 = ISO8601DateFormatter()
            let ymd = DateFormatter(); ymd.dateFormat = "yyyy-MM-dd"
            let exams: [Exam] = ((o["examenes"] as? [[String: Any]]) ?? []).compactMap { e in
                guard let id = e["id"] as? String, let n = e["nombre"] as? String, let f = e["fecha"] as? String, let d = ymd.date(from: f) else { return nil }
                return Exam(id: id, name: n, date: d)
            }.filter { $0.days >= 0 }.sorted { $0.date < $1.date }
            let tasks: [Task] = ((o["tareas"] as? [[String: Any]]) ?? []).compactMap { t in
                guard (t["hecha"] as? Bool) != true, let f = t["fin"] as? String, let d = iso.date(from: f) ?? iso2.date(from: f) else { return nil }
                let secs = d.timeIntervalSinceNow
                guard secs > -86400, secs < 8 * 86400 else { return nil }
                return Task(id: (t["uid"] as? String) ?? UUID().uuidString, title: (t["titulo"] as? String) ?? "Tarea", course: (t["curso"] as? String) ?? "", due: d)
            }.sorted { $0.due < $1.due }
            var down: [String] = []
            if let s = o["sesiones"] as? [String: Any] { if (s["moodle"] as? Bool) == false { down.append("Aula Virtual") }; if (s["classroom"] as? Bool) == false { down.append("Google Classroom") } }
            DispatchQueue.main.async {
                self.exams = exams; self.tasks = tasks; self.sessionsDown = down; self.loaded = true; self.error = nil
                self.alerts()
            }
        }.resume()
    }

    /// Un aviso al día: examen en menos de 24 h o sesión de Aula caída.
    private func alerts() {
        let day = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let d = UserDefaults.standard
        if let e = exams.first, e.days <= 1, d.string(forKey: "classesExamAlert") != "\(day)|\(e.id)" {
            d.set("\(day)|\(e.id)", forKey: "classesExamAlert")
            onAlert?(.exam(e.name, e.days == 0 ? "HOY" : "mañana"))
        } else if !sessionsDown.isEmpty, d.string(forKey: "classesSessionAlert") != String(day) {
            d.set(String(day), forKey: "classesSessionAlert")
            onAlert?(.classSession(sessionsDown.joined(separator: " y ")))
        }
    }
}
