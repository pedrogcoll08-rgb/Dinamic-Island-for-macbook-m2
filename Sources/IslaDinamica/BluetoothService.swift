import Foundation
import IOBluetooth

/// Avisa al conectar auriculares/dispositivos Bluetooth (con su batería si macOS la da), como los AirPods en el iPhone.
final class BluetoothService: NSObject {
    var onConnect: ((String, Int?, String) -> Void)?
    private var reg: IOBluetoothUserNotification?
    private var started = false
    private var known: Set<String> = []

    func start() {
        guard !started else { return }
        started = true
        reg = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        for d in (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? [] where d.isConnected() { known.insert(d.addressString ?? "") }
    }

    @objc func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? "Dispositivo"
        let addr = device.addressString ?? name
        if known.contains(addr) { return }
        known.insert(addr)
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        let kind = Self.kind(for: device, name: name)
        // macOS tarda un momento en saber la batería
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            let bat = Self.battery(addr: addr)
            self?.onConnect?(name, bat, kind)
        }
    }
    @objc func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) { known.remove(device.addressString ?? "") }

    static func kind(for d: IOBluetoothDevice, name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        if n.contains("mouse") || n.contains("ratón") { return "magicmouse.fill" }
        if n.contains("keyboard") || n.contains("teclado") { return "keyboard.fill" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left.fill" }
        switch d.deviceClassMajor {
        case 4: return "headphones"
        case 5: return "gamecontroller.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }

    /// Batería de un periférico leyéndola del registro de IOKit (teclado, ratón, auriculares con BatteryPercent).
    static func battery(addr: String) -> Int? {
        let want = addr.lowercased().replacingOccurrences(of: ":", with: "-")
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var svc = IOIteratorNext(it)
        while svc != 0 {
            defer { IOObjectRelease(svc); svc = IOIteratorNext(it) }
            let a = (IORegistryEntryCreateCFProperty(svc, "DeviceAddress" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String)?.lowercased().replacingOccurrences(of: ":", with: "-")
            if a == want, let p = IORegistryEntryCreateCFProperty(svc, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int { return p }
        }
        return nil
    }
}
