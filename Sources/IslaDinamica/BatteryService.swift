import Foundation
import IOKit.ps

/// Batería y cargador (IOKit). Avisa al enchufar/desenchufar y con batería baja.
final class BatteryService: ObservableObject {
    @Published var percent = 100
    @Published var charging = false
    @Published var pluggedIn = false
    @Published var minutesLeft: Int?

    var onPlugChange: ((Bool) -> Void)?
    var onLow: ((Int) -> Void)?
    private var source: CFRunLoopSource?
    private var started = false
    private var lowNotified: Set<Int> = []

    func start() {
        guard !started else { return }
        started = true
        read(initial: true)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<BatteryService>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.read(initial: false) }
        }, ctx).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func read(initial: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, mx = max(1, d[kIOPSMaxCapacityKey] as? Int ?? 100)
            let pct = Int((Double(cur) / Double(mx) * 100).rounded())
            let ac = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let chg = d[kIOPSIsChargingKey] as? Bool ?? false
            let t = d[kIOPSTimeToEmptyKey] as? Int
            let plugChanged = ac != pluggedIn
            percent = pct; charging = chg; minutesLeft = (t ?? -1) > 0 ? t : nil
            pluggedIn = ac
            if !initial && plugChanged { onPlugChange?(ac) }
            if !ac { for lvl in [20, 10, 5] where pct <= lvl && !lowNotified.contains(lvl) { lowNotified.insert(lvl); onLow?(pct); break } }
            else { lowNotified.removeAll() }
        }
    }
}
