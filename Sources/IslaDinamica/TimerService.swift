import Foundation
import AppKit

/// Temporizador integrado: aparece como actividad en vivo en el notch y avisa al terminar.
final class TimerService: ObservableObject {
    @Published var total: TimeInterval = 0
    @Published var remaining: TimeInterval = 0
    @Published var running = false
    @Published var paused = false
    var onDone: (() -> Void)?
    private var endDate: Date?
    private var tick: Timer?

    var active: Bool { running || paused }
    var progress: Double { total > 0 ? 1 - remaining / total : 0 }

    func start(minutes: Double) {
        total = minutes * 60; remaining = total; endDate = Date().addingTimeInterval(total)
        running = true; paused = false; schedule()
    }
    func pause() { guard running else { return }; remaining = max(0, endDate?.timeIntervalSinceNow ?? 0); running = false; paused = true; tick?.invalidate() }
    func resume() { guard paused else { return }; endDate = Date().addingTimeInterval(remaining); running = true; paused = false; schedule() }
    func cancel() { tick?.invalidate(); running = false; paused = false; remaining = 0; total = 0; endDate = nil }

    private func schedule() {
        tick?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.update() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common); tick = t
    }
    private func update() {
        guard let e = endDate else { return }
        remaining = max(0, e.timeIntervalSinceNow)
        if remaining <= 0 { tick?.invalidate(); running = false; paused = false; total = 0; NSSound(named: "Glass")?.play(); onDone?() }
    }
    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up)); let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
