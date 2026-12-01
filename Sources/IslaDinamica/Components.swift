import SwiftUI

extension AnyTransition {
    /// Entrada/salida del contenido: se desenfoca, encoge un poco hacia arriba y se desvanece (como la isla del iPhone).
    static var islaContent: AnyTransition {
        .modifier(active: BlurFade(radius: 10, opacity: 0, scale: 0.86), identity: BlurFade(radius: 0, opacity: 1, scale: 1))
    }
}
struct BlurFade: ViewModifier {
    var radius: CGFloat, opacity: Double, scale: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity).scaleEffect(scale, anchor: .top)
    }
}

/// Botón con el «rebote» al pulsar.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Barras del ecualizador con Core Animation: las anima la GPU, SwiftUI no vuelve a dibujar nada (antes gastaba ~8 % de CPU).
struct EqBars: NSViewRepresentable {
    var active: Bool
    var color: Color
    var scale: CGFloat = 1
    var live = true          // false: animación inventada (Claude escuchando/hablando, que no es música)
    func makeNSView(context: Context) -> EqView { let v = EqView(); v.wantsLive = live; return v }
    func updateNSView(_ v: EqView, context: Context) { v.wantsLive = live; v.configure(color: NSColor(color), active: active, scale: scale) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: EqView, context: Context) -> CGSize? { CGSize(width: 20.5 * scale, height: 17 * scale) }
}
final class EqView: NSView {
    private let bars: [CALayer] = (0..<4).map { _ in CALayer() }
    private var running = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for (i, l) in bars.enumerated() {
            l.frame = CGRect(x: CGFloat(i) * 5.5, y: 0, width: 3, height: 17)
            l.cornerRadius = 1.5
            layer?.addSublayer(l)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    private var scale: CGFloat = 1
    var wantsLive = true
    private var listening = false
    private var activeNow = false
    override var intrinsicContentSize: NSSize { NSSize(width: 20.5 * scale, height: 17 * scale) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { attachLive() } else { detachLive() }
    }
    private func attachLive() {
        guard wantsLive, !listening else { return }
        listening = true
        AudioLevelService.shared.add(self) { [weak self] lv in self?.apply(levels: lv) }
    }
    private func detachLive() {
        guard listening else { return }
        listening = false
        AudioLevelService.shared.remove(self)
    }
    /// Altura de cada barra = energía real de su banda de frecuencias en este instante.
    private func apply(levels: [Float]) {
        guard activeNow, AudioLevelService.shared.live else { return }
        // la propia Core Animation suaviza entre una lectura y la siguiente (0,07 s): se actualiza menos veces y se ve igual de fluido
        CATransaction.begin(); CATransaction.setAnimationDuration(0.07); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        for (i, l) in bars.enumerated() where i < levels.count {
            if l.animation(forKey: "eq") != nil { l.removeAnimation(forKey: "eq") }
            l.transform = CATransform3DMakeScale(1, CGFloat(0.16 + 0.84 * levels[i]), 1)
        }
        CATransaction.commit()
    }
    func configure(color: NSColor, active: Bool, scale s: CGFloat = 1) {
        if s != scale {
            scale = s
            for (i, l) in bars.enumerated() { l.frame = CGRect(x: CGFloat(i) * 5.5 * s, y: 0, width: 3 * s, height: 17 * s); l.cornerRadius = 1.5 * s }
            invalidateIntrinsicContentSize()
        }
        for l in bars { l.backgroundColor = color.cgColor }
        activeNow = active
        if window != nil { if wantsLive { attachLive() } else { detachLive() } }
        // animación de reserva: solo si no hay captura real (sin permiso) o no es música
        let fallback = active && !(wantsLive && AudioLevelService.shared.live)
        guard fallback != running else { return }
        running = fallback
        let active = fallback
        for (i, l) in bars.enumerated() {
            l.removeAllAnimations()
            if active {
                let a = CABasicAnimation(keyPath: "transform.scale.y")
                a.fromValue = 0.22; a.toValue = 1.0
                a.duration = [0.43, 0.56, 0.37, 0.64][i]
                a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.timeOffset = Double(i) * 0.19
                l.add(a, forKey: "eq")
                l.transform = CATransform3DIdentity
            } else { l.transform = CATransform3DMakeScale(1, 0.22, 1) }
        }
    }
}

/// Tres puntos que laten (Claude pensando), también con Core Animation.
struct ThinkingDots: NSViewRepresentable {
    func makeNSView(context: Context) -> DotsView { DotsView() }
    func updateNSView(_ v: DotsView, context: Context) {}
}
final class DotsView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for i in 0..<3 {
            let l = CALayer()
            l.frame = CGRect(x: CGFloat(i) * 9, y: 6, width: 5, height: 5)
            l.cornerRadius = 2.5
            l.backgroundColor = NSColor(red: 1, green: 0.55, blue: 0.4, alpha: 1).cgColor
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0.3; a.toValue = 1; a.duration = 0.5; a.autoreverses = true; a.repeatCount = .infinity
            a.timeOffset = Double(i) * 0.17
            l.add(a, forKey: "dot")
            layer?.addSublayer(l)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: 23, height: 17) }
}

/// Imagen que cambia con un fundido suave en vez de un cambio brusco.
/// La imagen vieja se queda opaca debajo mientras la nueva aparece encima (sin «bajón» de brillo) y luego desaparece.
/// Se apoya en la identidad de la vista (`.id(version)`), no en estado propio: así siempre pinta la imagen actual.
struct CrossfadeImage: View {
    var image: NSImage?
    var version: Int
    var duration: Double = 0.9
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .id(version)
                    .transition(.asymmetric(insertion: .opacity,
                                            removal: .opacity.animation(.linear(duration: 0.01).delay(duration))))
            }
        }
        .animation(.easeInOut(duration: duration), value: version)
    }
}

struct ArtView: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var version: Int?
    var body: some View {
        Group {
            if let version, image != nil { CrossfadeImage(image: image, version: version, duration: 0.7) }
            else if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.28), Color(white: 0.14)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

func batterySymbol(_ pct: Int, charging: Bool) -> String {
    if charging { return "battery.100percent.bolt" }
    switch pct {
    case 88...: return "battery.100percent"
    case 63..<88: return "battery.75percent"
    case 38..<63: return "battery.50percent"
    case 13..<38: return "battery.25percent"
    default: return "battery.0percent"
    }
}

extension Text {
    func islaTitle() -> some View { self.font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1) }
    func islaSub() -> some View { self.font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.58)).lineLimit(1) }
}

/// Barra de progreso de la canción con Core Animation: se programa UNA vez («llega al final en X segundos») y la mueve la GPU.
/// Antes SwiftUI la redibujaba 60 veces por segundo y gastaba ~10 % de CPU solo con la música desplegada.
struct CAProgress: NSViewRepresentable {
    var fraction: Double
    var remaining: Double
    var playing: Bool
    var color: Color
    func makeNSView(context: Context) -> ProgressNSView { ProgressNSView() }
    func updateNSView(_ v: ProgressNSView, context: Context) { v.set(fraction: fraction, remaining: remaining, playing: playing, color: NSColor(color)) }
}
final class ProgressNSView: NSView {
    private let fill = CALayer()
    private var fraction = 0.0, remaining = 0.0, playing = false
    private var lastKey = ""
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.cornerRadius = 2.5
        layer?.addSublayer(fill)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); lastKey = ""; apply() }
    func set(fraction f: Double, remaining r: Double, playing p: Bool, color: NSColor) {
        fill.backgroundColor = color.cgColor
        // solo se reprograma si cambió algo de verdad (posición saltada, pausa, otra canción): no a cada fotograma
        let drift = abs(f - (presentationFraction() ?? f))
        let key = "\(p)|\(Int(r))"
        if key == lastKey && drift < 0.012 { return }
        fraction = f; remaining = r; playing = p; lastKey = key
        apply()
    }
    private func presentationFraction() -> Double? {
        guard bounds.width > 0, let w = fill.presentation()?.bounds.width else { return nil }
        return Double(w / bounds.width)
    }
    private func apply() {
        let w = bounds.width, h = bounds.height
        guard w > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        fill.removeAllAnimations()
        fill.position = CGPoint(x: 0, y: h / 2)
        let start = CGFloat(max(0.0, min(1.0, fraction))) * w
        fill.bounds = CGRect(x: 0, y: 0, width: max(5, start), height: h)
        CATransaction.commit()
        if playing && remaining > 0.2 {
            let a = CABasicAnimation(keyPath: "bounds.size.width")
            a.fromValue = max(5, start); a.toValue = w
            a.duration = remaining; a.timingFunction = CAMediaTimingFunction(name: .linear)
            fill.add(a, forKey: "progress")
            CATransaction.begin(); CATransaction.setDisableActions(true)
            fill.bounds = CGRect(x: 0, y: 0, width: w, height: h)      // valor final del modelo (al terminar se queda al 100 %)
            CATransaction.commit()
        }
    }
}
