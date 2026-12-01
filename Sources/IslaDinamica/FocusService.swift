import Foundation
import Intents

/// Modo Concentración / No molestar (como en la isla del iPhone). macOS solo dice si hay un Focus activo, no cuál.
final class FocusService {
    var onChange: ((Bool) -> Void)?
    private var last: Bool?
    private var timer: Timer?

    func start() {
        INFocusStatusCenter.default.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            DispatchQueue.main.async { self?.begin() }
        }
    }
    private func begin() {
        last = INFocusStatusCenter.default.focusStatus.isFocused
        timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = INFocusStatusCenter.default.focusStatus.isFocused
            if let now, now != self.last { self.last = now; self.onChange?(now) }
        }
        timer?.tolerance = 3
    }
}
