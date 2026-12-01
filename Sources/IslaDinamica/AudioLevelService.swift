import Foundation
import CoreAudio
import AudioToolbox
import Accelerate

/// Niveles del audio que suena en el Mac, EN TIEMPO REAL, para mover el ecualizador de la isla.
/// Usa una «captura de audio del sistema» de CoreAudio (macOS 14.2+): no cambia ni silencia nada, solo escucha lo que sale por los altavoces.
/// Hace una FFT de 1024 muestras y reparte la energía en 4 bandas (graves, medios-graves, medios, agudos), una por barra.
final class AudioLevelService {
    static let shared = AudioLevelService()

    /// Mientras sea false (sin permiso o sin captura) las barras usan una animación de reserva.
    private(set) var live = false
    private(set) var last: [Float] = [0, 0, 0, 0]       // último reparto por bandas (para depurar)

    private var listeners: [ObjectIdentifier: (AnyObject, ([Float]) -> Void)] = [:]
    private let queue = DispatchQueue(label: "isla.audio.levels", qos: .userInteractive)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var running = false
    private var stopWork: DispatchWorkItem?

    // análisis
    private let n = 1024
    private let log2n: vDSP_Length = 10
    private var fft: FFTSetup?
    private var window = [Float](repeating: 0, count: 1024)
    private var ring = [Float](repeating: 0, count: 1024)
    private var ringPos = 0
    private var real = [Float](repeating: 0, count: 512)
    private var imag = [Float](repeating: 0, count: 512)
    private var windowed = [Float](repeating: 0, count: 1024)
    private var sampleRate: Float = 48000
    private var smooth = [Float](repeating: 0, count: 4)
    private var peak = [Float](repeating: 0.0001, count: 4)
    private var lastEmit = 0.0
    var emitInterval: Double { let hz = UserDefaults.standard.double(forKey: "eqHz"); return 1.0 / (hz > 0 ? hz : 24) }
    private var zeroSince: Double?

    private init() {
        fft = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
        vDSP_hann_window(&window, 1024, Int32(vDSP_HANN_NORM))
    }

    // MARK: escuchas
    func add(_ owner: AnyObject, _ f: @escaping ([Float]) -> Void) {
        listeners[ObjectIdentifier(owner)] = (owner, f)
        stopWork?.cancel(); stopWork = nil
        startIfNeeded()
    }
    func remove(_ owner: AnyObject) {
        listeners[ObjectIdentifier(owner)] = nil
        if listeners.isEmpty {
            // se apaga 8 s después de que nadie lo mire (así no gasta nada cuando la isla está oculta)
            let w = DispatchWorkItem { [weak self] in if self?.listeners.isEmpty == true { self?.stop() } }
            stopWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
        }
    }

    // MARK: captura
    private func defaultOutputUID() -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = AudioObjectID(0); var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return nil }
        var uidAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?; var usize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &uidAddr, 0, nil, &usize, &uid) == noErr, let u = uid?.takeRetainedValue() else { return nil }
        return u as String
    }

    /// true si la salida por defecto es Bluetooth (auriculares, AirPods…). Capturar el audio con ellos abre el canal del micrófono
    /// y macOS los pasa a modo «llamada» (sonido hueco y de baja calidad), así que ahí NO se captura: las barras usan la animación de reserva.
    private func defaultOutputIsBluetooth() -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = AudioObjectID(0); var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return false }
        var tAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var t: UInt32 = 0; var tsize = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &tAddr, 0, nil, &tsize, &t) == noErr else { return false }
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    private func startIfNeeded() {
        guard !running else { return }
        guard !defaultOutputIsBluetooth() else { live = false; return }
        guard #available(macOS 14.2, *), let outUID = defaultOutputUID() else { return }
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.name = "Isla"
        desc.muteBehavior = .unmuted        // NO silencia ni cambia el audio
        desc.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(desc, &tap) == noErr else { return }
        tapID = tap

        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Isla tap",
            kAudioAggregateDeviceUIDKey: "isla.tap." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var agID = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(agg as CFDictionary, &agID) == noErr else { AudioHardwareDestroyProcessTap(tap); tapID = AudioObjectID(kAudioObjectUnknown); return }
        aggID = agID

        // formato real de la captura (frecuencia de muestreo)
        var fmtAddr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var asbd = AudioStreamBasicDescription(); var asz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        if AudioObjectGetPropertyData(tap, &fmtAddr, 0, nil, &asz, &asbd) == noErr, asbd.mSampleRate > 0 { sampleRate = Float(asbd.mSampleRate) }

        var pid: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&pid, agID, queue) { [weak self] _, inData, _, _, _ in
            self?.process(inData)
        }
        guard status == noErr, let p = pid, AudioDeviceStart(agID, p) == noErr else { stop(); return }
        procID = p
        running = true
        zeroSince = nil
    }

    func stop() {
        stopWork?.cancel(); stopWork = nil
        if aggID != kAudioObjectUnknown {
            if let p = procID { AudioDeviceStop(aggID, p); AudioDeviceDestroyIOProcID(aggID, p) }
            AudioHardwareDestroyAggregateDevice(aggID)
        }
        if tapID != kAudioObjectUnknown { if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) } }
        procID = nil; aggID = AudioObjectID(kAudioObjectUnknown); tapID = AudioObjectID(kAudioObjectUnknown)
        running = false; live = false
    }

    /// Si cambia el altavoz (AirPods, HDMI…) la captura se rehace sobre el nuevo.
    func outputChanged() {
        if running { stop() }
        if !listeners.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.startIfNeeded() } }
    }

    // MARK: análisis (hilo de audio)
    private func process(_ list: UnsafePointer<AudioBufferList>?) {
        guard let list else { return }
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        var anyNonZero = false
        // mezcla a mono y rellena el anillo de 1024 muestras
        for buf in abl {
            guard let data = buf.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let ch = max(1, Int(buf.mNumberChannels)), frames = Int(buf.mDataByteSize) / (MemoryLayout<Float>.size * ch)
            for i in 0..<frames {
                var s: Float = 0
                for c in 0..<ch { s += data[i * ch + c] }
                s /= Float(ch)
                if s != 0 { anyNonZero = true }
                ring[ringPos] = s; ringPos = (ringPos + 1) & (n - 1)
            }
            break            // con un solo buffer basta (estéreo entrelazado o primer canal)
        }
        let now = CFAbsoluteTimeGetCurrent()
        if anyNonZero { zeroSince = nil; live = true } else {
            if zeroSince == nil { zeroSince = now }
            if now - (zeroSince ?? now) > 4 { live = false }          // silencio total durante 4 s o permiso denegado: se usa la animación de reserva
        }
        guard now - lastEmit > emitInterval else { return }

        lastEmit = now

        // ventana de Hann sobre las últimas 1024 muestras
        for i in 0..<n { windowed[i] = ring[(ringPos + i) & (n - 1)] }
        vDSP_vmul(windowed, 1, window, 1, &windowed, 1, vDSP_Length(n))
        var bands = [Float](repeating: 0, count: 4)
        windowed.withUnsafeBufferPointer { wp in
            real.withUnsafeMutableBufferPointer { rp in
                imag.withUnsafeMutableBufferPointer { ip in
                    var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
                    vDSP_fft_zrip(fft!, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    let binHz = sampleRate / Float(n)
                    let edges: [Float] = [40, 250, 1000, 4000, 12000]
                    for b in 0..<4 {
                        let lo = max(1, Int(edges[b] / binHz)), hi = min(n / 2 - 1, max(lo + 1, Int(edges[b + 1] / binHz)))
                        var e: Float = 0
                        for k in lo..<hi { e += rp[k] * rp[k] + ip[k] * ip[k] }
                        bands[b] = (e / Float(hi - lo)).squareRoot() / Float(n)
                    }
                }
            }
        }
        // normalización adaptativa (cada banda contra su propio máximo reciente) y suavizado: sube rápido, baja despacio
        var out = [Float](repeating: 0, count: 4)
        for b in 0..<4 {
            peak[b] = max(bands[b], peak[b] * 0.995, 0.00002)
            let v = powf(min(1, bands[b] / peak[b]), 0.7)
            smooth[b] = v > smooth[b] ? smooth[b] + (v - smooth[b]) * 0.65 : smooth[b] + (v - smooth[b]) * 0.22
            out[b] = smooth[b]
        }
        let isLive = live
        DispatchQueue.main.async { [weak self] in
            guard let self, isLive else { return }
            self.last = out
            for (_, l) in self.listeners.values { l(out) }
        }
    }
}
