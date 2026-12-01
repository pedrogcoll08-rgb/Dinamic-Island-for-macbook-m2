import AppKit
import AVFoundation
import MediaPlayer

// Reproductor de PRUEBA: publica «Reproduciendo ahora» (título, artista, carátula) y suena un tono muy bajito.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let palettes: [(NSColor, NSColor, String)] = [
    (NSColor(red: 0.95, green: 0.25, blue: 0.45, alpha: 1), NSColor(red: 0.25, green: 0.2, blue: 0.9, alpha: 1), "Noches de Neón"),
    (NSColor(red: 0.1, green: 0.8, blue: 0.5, alpha: 1), NSColor(red: 0.0, green: 0.35, blue: 0.5, alpha: 1), "Bosque Eléctrico"),
    (NSColor(red: 1.0, green: 0.75, blue: 0.1, alpha: 1), NSColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1), "Atardecer Rojo"),
]
var idx = 0
func art() -> NSImage {
    let img = NSImage(size: NSSize(width: 600, height: 600))
    img.lockFocus()
    NSGradient(colors: [palettes[idx].0, palettes[idx].1])!.draw(in: NSRect(x: 0, y: 0, width: 600, height: 600), angle: 55)
    NSColor.white.withAlphaComponent(0.9).setFill()
    NSBezierPath(ovalIn: NSRect(x: 200, y: 200, width: 200, height: 200)).fill()
    img.unlockFocus(); return img
}
// tono de 40 s generado en memoria
let sr = 44100.0, secs = 40.0
let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(sr * secs))!
buf.frameLength = buf.frameCapacity
for c in 0..<2 { let p = buf.floatChannelData![c]; for i in 0..<Int(buf.frameLength) { p[i] = Float(sin(Double(i) * 2 * .pi * 220 / sr) * 0.08 * (0.5 + 0.5 * sin(Double(i) / sr * 2))) } }
let engine = AVAudioEngine(), node = AVAudioPlayerNode()
engine.attach(node); engine.connect(node, to: engine.mainMixerNode, format: fmt)
try engine.start()
node.scheduleBuffer(buf, at: nil, options: .loops)
node.play()

let center = MPNowPlayingInfoCenter.default()
var image = art()
var started = Date(), pausedAt: Double? = nil
func publish(playing: Bool) {
    let el = pausedAt ?? Date().timeIntervalSince(started)
    center.nowPlayingInfo = [
        MPMediaItemPropertyTitle: palettes[idx].2,
        MPMediaItemPropertyArtist: "Isla Dinámica",
        MPMediaItemPropertyAlbumTitle: "Prueba",
        MPMediaItemPropertyPlaybackDuration: 214.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: el,
        MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: image.size) { _ in image },
    ]
    center.playbackState = playing ? .playing : .paused
}
let rc = MPRemoteCommandCenter.shared()
rc.playCommand.addTarget { _ in if let p = pausedAt { started = Date().addingTimeInterval(-p); pausedAt = nil }; node.play(); publish(playing: true); return .success }
rc.pauseCommand.addTarget { _ in
    pausedAt = Date().timeIntervalSince(started); node.pause(); publish(playing: false)
    if CommandLine.arguments.contains("flaky") { let keep = center.nowPlayingInfo; center.nowPlayingInfo = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { center.nowPlayingInfo = keep } }
    return .success }
rc.togglePlayPauseCommand.addTarget { _ in
    if pausedAt == nil { pausedAt = Date().timeIntervalSince(started); node.pause(); publish(playing: false)
        if CommandLine.arguments.contains("flaky") { let keep = center.nowPlayingInfo; center.nowPlayingInfo = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { center.nowPlayingInfo = keep } } }
    else { started = Date().addingTimeInterval(-(pausedAt ?? 0)); pausedAt = nil; node.play(); publish(playing: true) }
    return .success }
rc.nextTrackCommand.addTarget { _ in idx = (idx + 1) % palettes.count; image = art(); started = Date(); publish(playing: pausedAt == nil); return .success }
rc.changePlaybackPositionCommand.addTarget { e in
    if let ev = e as? MPChangePlaybackPositionCommandEvent { started = Date().addingTimeInterval(-ev.positionTime); if pausedAt != nil { pausedAt = ev.positionTime }; publish(playing: pausedAt == nil) }
    return .success }
publish(playing: true)
if CommandLine.arguments.contains("flaky") {
    // imita a un reproductor web en Chrome: cada pocos segundos vuelve a poner MediaMetadata y la carátula tarda en llegar (llega la info SIN carátula);
    // y al pausar, durante un rato la info llega vacía
    Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
        guard var info = center.nowPlayingInfo else { return }
        let art = info[MPMediaItemPropertyArtwork]
        info[MPMediaItemPropertyArtwork] = nil
        center.nowPlayingInfo = info
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { var i2 = center.nowPlayingInfo ?? info; i2[MPMediaItemPropertyArtwork] = art; center.nowPlayingInfo = i2 }
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }
app.run()
