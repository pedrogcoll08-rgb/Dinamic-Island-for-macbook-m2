import Foundation
import Combine
import Speech
import AVFoundation

/// Dictado por voz (reconocimiento de voz de macOS, en el propio Mac cuando se puede). Termina solo tras ~1,5 s de silencio.
final class VoiceService: NSObject, ObservableObject {
    @Published var listening = false
    @Published var transcript = ""
    @Published var level: Float = 0

    var onFinal: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Timer?
    private var lastChange = Date(), startedAt = Date()
    private var gotSpeech = false

    func start() {
        SFSpeechRecognizer.requestAuthorization { [weak self] st in
            DispatchQueue.main.async {
                guard st == .authorized else { self?.onError?("Falta el permiso de Reconocimiento de voz (Ajustes del Sistema › Privacidad y seguridad)."); return }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard ok else { self?.onError?("Falta el permiso del micrófono (Ajustes del Sistema › Privacidad y seguridad › Micrófono)."); return }
                        self?.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        teardown()
        guard let rec = recognizer, rec.isAvailable else { onError?("El reconocimiento de voz no está disponible ahora."); return }
        transcript = ""; gotSpeech = false; startedAt = Date(); lastChange = Date()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req

        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0 else { onError?("No encuentro ningún micrófono."); return }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
            req.append(buf)
            guard let ch = buf.floatChannelData?[0] else { return }
            var sum: Float = 0
            let n = Int(buf.frameLength)
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(max(n, 1)))
            DispatchQueue.main.async { self?.level = min(1, rms * 9) }
        }
        engine.prepare()
        do { try engine.start() } catch { onError?("No he podido abrir el micrófono."); teardown(); return }
        listening = true

        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.listening else { return }
                if let r = result {
                    let t = r.bestTranscription.formattedString
                    if t != self.transcript { self.transcript = t; self.lastChange = Date(); self.gotSpeech = !t.isEmpty }
                    if r.isFinal { self.finish() }
                } else if error != nil { self.finish() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.listening else { return }
            let quiet = Date().timeIntervalSince(self.lastChange)
            if self.gotSpeech && quiet > 1.5 { self.finish() }
            else if !self.gotSpeech && Date().timeIntervalSince(self.startedAt) > 9 { self.cancel(); self.onError?("No te he oído. Pulsa el micro y vuelve a hablar.") }
            else if Date().timeIntervalSince(self.startedAt) > 60 { self.finish() }
        }
    }

    /// Termina de escuchar y entrega lo dicho.
    func finish() {
        guard listening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        teardown()
        if text.isEmpty { onError?("No te he oído. Pulsa el micro y vuelve a hablar.") } else { onFinal?(text) }
    }
    func cancel() { teardown() }

    private func teardown() {
        timer?.invalidate(); timer = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); request = nil
        task?.cancel(); task = nil
        listening = false; level = 0
    }
}
