import Foundation
import CoreAudio
import AudioToolbox
import AppKit
import ApplicationServices

/// Volumen (CoreAudio) y brillo (DisplayServices) → HUD en la isla.
/// Con permiso de Accesibilidad puede además tragarse las teclas y ocultar el HUD gris de macOS.
final class SystemHUDService {
    var onVolume: ((Float, Bool) -> Void)?
    var onBrightness: ((Float) -> Void)?

    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var lastVolume: Float = -1, lastMuted = false, lastBrightness: Float = -1
    private var timer: DispatchSourceTimer?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    private typealias GetB = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetB = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var getB: GetB?
    private var setB: SetB?

    func start() {
        if let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) {
            getB = unsafeBitCast(dlsym(h, "DisplayServicesGetBrightness"), to: GetB?.self)
            setB = unsafeBitCast(dlsym(h, "DisplayServicesSetBrightness"), to: SetB?.self)
        }
        lastBrightness = brightness() ?? -1
        refreshDevice()
        lastVolume = volume() ?? -1; lastMuted = muted()
        listenDefaultDeviceChange()
        AudioLevelService.shared.startMicGuard()
        // sondeo suave del brillo (no hay notificación pública)
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 0.5, leeway: .milliseconds(300))
        t.setEventHandler { [weak self] in self?.pollBrightness() }
        t.resume(); timer = t
        if Pref.bool("replaceHUD") { enableKeyTap() }
    }

    func stop() { timer?.cancel(); timer = nil; disableKeyTap() }

    // MARK: brillo
    func brightness() -> Float? {
        guard let g = getB else { return nil }
        var v: Float = 0
        return g(CGMainDisplayID(), &v) == 0 ? v : nil
    }
    private func pollBrightness() {
        guard Pref.bool("hud"), let b = brightness() else { return }
        if lastBrightness >= 0, abs(b - lastBrightness) > 0.004 { onBrightness?(b) }
        lastBrightness = b
    }

    // MARK: volumen
    private func refreshDevice() {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = AudioObjectID(0); var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        if dev != deviceID { deviceID = dev; listenVolume(dev) }
    }
    private func listenDefaultDeviceChange() {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.refreshDevice(); self?.lastVolume = self?.volume() ?? -1
            AudioLevelService.shared.outputChanged()
            // macOS cambia la entrada un instante después de la salida: se revisa varias veces
            for d in [0.3, 1.5, 4.0] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { AudioLevelService.shared.keepBluetoothInMusicMode() } }
        }
    }
    private func listenVolume(_ dev: AudioObjectID) {
        for sel in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(dev, &addr, .main) { [weak self] _, _ in self?.volumeChanged() }
        }
    }
    private func volumeChanged() {
        guard Pref.bool("hud") else { return }
        let v = volume() ?? 0, m = muted()
        if v != lastVolume || m != lastMuted { lastVolume = v; lastMuted = m; onVolume?(v, m) }
    }
    func volume() -> Float? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var v: Float32 = 0; var size = UInt32(4)
        return AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }
    func muted() -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var m: UInt32 = 0; var size = UInt32(4)
        return AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &m) == noErr && m != 0
    }
    private func setVolume(_ v: Float) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var x = max(0, min(1, v))
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, 4, &x)
    }
    private func setMuted(_ m: Bool) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var x: UInt32 = m ? 1 : 0
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, 4, &x)
    }

    // MARK: teclas (opcional, pide Accesibilidad)
    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestTrust() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    func enableKeyTap() {
        guard tap == nil, Self.trusted else { return }
        let mask = CGEventMask(1 << 14)     // NX_SYSDEFINED
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<SystemHUDService>.fromOpaque(ctx).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }; return Unmanaged.passUnretained(event) }
            guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
            let code = Int((ns.data1 & 0xFFFF0000) >> 16), down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            guard [0, 1, 2, 3, 7].contains(code) else { return Unmanaged.passUnretained(event) }
            if down { DispatchQueue.main.async { me.handleKey(code, option: ns.modifierFlags.contains(.option) && ns.modifierFlags.contains(.shift)) } }
            return nil      // se traga la tecla: el HUD de macOS no sale
        }, userInfo: ctx) else { return }
        tap = t
        tapSource = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }
    func disableKeyTap() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; tapSource = nil
    }
    private func handleKey(_ code: Int, option fine: Bool) {
        let step: Float = fine ? 1.0 / 64 : 1.0 / 16
        switch code {
        case 0: if muted() { setMuted(false) }; setVolume((volume() ?? 0) + step)
        case 1: setVolume((volume() ?? 0) - step)
        case 7: setMuted(!muted())
        case 2, 3:
            let b = (brightness() ?? 0.5) + (code == 2 ? step : -step)
            _ = setB?(CGMainDisplayID(), max(0, min(1, b)))
        default: break
        }
    }
}
