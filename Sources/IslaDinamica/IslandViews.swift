import SwiftUI
import UniformTypeIdentifiers

// MARK: raíz
struct IslandRoot: View {
    @ObservedObject var m: IslandModel
    let np: NowPlayingService
    let timer: TimerService
    let battery: BatteryService
    let claude: ClaudeService
    let code: ClaudeCodeService
    @AppStorage("style") private var style = "glass"

    private let open = Animation.spring(response: 0.46, dampingFraction: 0.74)
    private let close = Animation.spring(response: 0.40, dampingFraction: 0.86)

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            island
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var island: some View {
        let shape = NotchShape(topR: IslandModel.flare, botR: m.bottomRadius)
        return ZStack(alignment: .top) {
            background(shape)
            content
                .padding(.horizontal, IslandModel.flare)
                .frame(width: m.size.width, height: m.size.height, alignment: .top)
        }
        .frame(width: m.size.width, height: m.size.height, alignment: .top)
        .clipShape(shape)
        .shadow(color: .black.opacity(style != "solid" ? 0 : (m.phase == .expanded || m.phase == .drop ? 0.38 : (m.phase == .idle ? 0 : 0.2))), radius: m.phase == .expanded ? 18 : 8, y: 7)
        .opacity(m.phase == .idle ? 0.001 : 1)
        .animation(m.phase == .expanded || m.phase == .drop || m.phase == .peek ? open : close, value: m.phase)
        .animation(open, value: m.tab)
        .animation(open, value: m.searchRows)
        .animation(open, value: m.transient)
        .contentShape(shape)
        .onTapGesture { if m.phase == .compact || m.phase == .peek || m.phase == .hud { m.expand(nil) } }
    }

    /// Fondo: negro como el notch (modo «Sólido») o Liquid Glass de macOS 26. En compacto siempre es negro para fundirse con el notch físico.
    private func background(_ shape: NotchShape) -> some View {
        let glassy = style != "solid" && (m.phase == .expanded || m.phase == .peek || m.phase == .drop)
        // el cristal (desenfoque en vivo de lo que hay detrás) SOLO existe mientras está a la vista: invisible pero presente seguía gastando GPU/CPU
        return ZStack {
            shape.fill(Color.black).opacity(glassy ? 0 : 1)
            if glassy { glassLayer().transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.28), value: glassy)
        .environment(\.colorScheme, .dark)
    }

    /// Cristal de Apple (Liquid Glass) en 3 capas: 1) desenfoque fuerte que iguala el color de lo que hay detrás, 2) un tinte uniforme del modo,
    /// 3) el material «glassEffect» del sistema (refracción y brillo en los bordes). La forma sobresale por ARRIBA de la pantalla para que el
    /// borde brillante y la refracción del canto superior caigan fuera de la vista: así no se ve la línea del color de la ventana de detrás.
    @ViewBuilder private func glassLayer() -> some View {
        let w = m.size.width, h = m.size.height, bleed: CGFloat = 36
        let tall = NotchShape(topR: IslandModel.flare, botR: m.bottomRadius)
        let tint: Color = style == "clear" ? Color(white: 0.0) : Color(white: 0.04)
        let tintOpacity: Double = style == "clear" ? 0.24 : 0.50
        ZStack {
            VisualEffect(material: style == "clear" ? .underWindowBackground : .hudWindow)
            if style == "tinted" { ReflectionBackdrop(np: np).frame(width: w, height: h + bleed) }
            else { tint.opacity(tintOpacity) }
            LinearGradient(colors: [.white.opacity(0.11), .white.opacity(0.0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55))   // brillo de cristal
            if style == "clear" { Color.clear.glassEffect(.clear, in: tall) }
            else if style == "tinted" { Color.clear.glassEffect(.regular, in: tall) }
            else { Color.clear.glassEffect(.regular, in: tall) }
        }
        .clipShape(tall)
        .overlay(tall.stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .frame(width: w, height: h + bleed)
        .frame(width: w, height: h, alignment: .bottom)
    }

    @ViewBuilder private var content: some View {
        switch m.phase {
        case .idle: Color.clear
        case .compact: CompactView(m: m, np: np, timer: timer, claude: claude, code: code).transition(.islaContent)
        case .hud: HUDView(m: m, battery: battery).transition(.islaContent)
        case .peek: PeekView(m: m, np: np, timer: timer).transition(.islaContent)
        case .expanded: ExpandedView(m: m, np: np, timer: timer, battery: battery, claude: claude, code: code).transition(.islaContent)
        case .drop: DropView(m: m).transition(.islaContent)
        }
    }
}

// MARK: compacto (actividades junto al notch)
struct CompactView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var np: NowPlayingService
    @ObservedObject var timer: TimerService
    @ObservedObject var claude: ClaudeService
    @ObservedObject var code: ClaudeCodeService

    var body: some View {
        let music = np.sessionVisible && Pref.bool("nowPlaying")
        HStack(spacing: 0) {
            leading(music).frame(width: m.ear, alignment: .center)
            Spacer(minLength: m.notchW)
            trailing(music).frame(width: m.ear, alignment: .center)
        }
        .frame(height: m.notchH)
    }
    private var codeActive: Bool { Pref.bool("codeLive") && code.active }
    @ViewBuilder private func leading(_ music: Bool) -> some View {
        if codeActive && !(music && claude.phase == .idle) {
            Image(systemName: code.waiting.isEmpty ? "chevron.left.forwardslash.chevron.right" : "exclamationmark.bubble.fill")
                .font(.system(size: 14, weight: .bold)).foregroundStyle(code.waiting.isEmpty ? Color(red: 1, green: 0.55, blue: 0.4) : Color.orange)
        }
        else if claude.phase != .idle { Image(systemName: "sparkle").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.4)) }
        else if music { ArtView(image: np.artwork, size: 22, radius: 6) }
        else if timer.active { Image(systemName: "timer").font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange) }
    }
    @ViewBuilder private func trailing(_ music: Bool) -> some View {
        if codeActive {
            if !code.waiting.isEmpty { Text("Permiso").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.orange) }
            else if let s = code.working.min(by: { $0.start < $1.start }) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(ClaudeCodeService.format(Date().timeIntervalSince(s.start))).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Color(red: 1, green: 0.55, blue: 0.4))
                }
            }
        }
        else if claude.phase != .idle {
            if claude.phase == .thinking { ThinkingDots() } else { EqBars(active: true, color: Color(red: 1, green: 0.55, blue: 0.4), live: false) }
        } else if timer.active && music {
            Text(TimerService.format(timer.remaining)).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.orange)
        } else if music {
            if np.playing { EqBars(active: true, color: np.accent) }
            else { Image(systemName: "pause.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.55)) }
        }
        else if timer.active {
            Text(TimerService.format(timer.remaining)).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.orange)
        }
    }
}

// MARK: HUD (volumen, brillo, carga, desbloqueo)
struct HUDView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var battery: BatteryService
    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: 86, alignment: .center)
            Spacer(minLength: m.notchW)
            right.frame(width: 86, alignment: .center)
        }
        .frame(height: m.notchH)
    }
    @ViewBuilder private var left: some View {
        switch m.transient {
        case .volume(let v, let mute): Image(systemName: mute || v <= 0.001 ? "speaker.slash.fill" : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        case .brightness: Image(systemName: "sun.max.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        case .charging(_, let plugged): Image(systemName: plugged ? "bolt.fill" : "battery.50percent").font(.system(size: 15, weight: .semibold)).foregroundStyle(plugged ? Color.green : .white)
        case .lowBattery: Image(systemName: "battery.25percent").font(.system(size: 15, weight: .semibold)).foregroundStyle(.red)
        case .focus(let on): Image(systemName: on ? "moon.fill" : "moon").font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? Color(red: 0.55, green: 0.5, blue: 1) : .white.opacity(0.7))
        case .unlock: Image(systemName: "lock.open.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).transition(.scale.combined(with: .opacity))
        default: EmptyView()
        }
    }
    @ViewBuilder private var right: some View {
        switch m.transient {
        case .volume(let v, let mute): Level(value: mute ? 0 : Double(v))
        case .brightness(let b): Level(value: Double(b))
        case .charging(let p, _): Text("\(p)%").font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
        case .lowBattery(let p): Text("\(p)%").font(.system(size: 12.5, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.red)
        case .focus(let on): Text(on ? "Concentración" : "Desactivada").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7)
        case .unlock: Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.green)
        default: EmptyView()
        }
    }
}
struct Level: View {
    var value: Double
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.25))
            Capsule().fill(.white).frame(width: max(4, 56 * value))
        }
        .frame(width: 56, height: 5)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: value)
    }
}

// MARK: peek (cambio de canción, auriculares, temporizador terminado)
extension PeekView {
    var isCall: Bool { if case .call = m.transient { return true }; return false }
    func pill(_ t: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(c == .green ? Color.black : .white).frame(width: 104, height: 28).background(c == .green ? Color.green : Color.red.opacity(0.85), in: Capsule()) }.buttonStyle(PressStyle())
    }
}

struct PeekView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var np: NowPlayingService
    @ObservedObject var timer: TimerService
    var body: some View {
        if m.transient == .track { trackPeek } else { standard }
    }

    /// Cambio de canción: portada grande a la izquierda, ecualizador grande a la derecha y título/artista debajo del notch.
    private var trackPeek: some View {
        let flank = (m.bodyWidth - m.notchW) / 2
        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                ArtView(image: np.artwork, size: 58, radius: 14, version: np.artVersion)
                    .shadow(color: np.accent.opacity(0.5), radius: 10, y: 3)
                    .frame(width: flank, alignment: .center)
                Spacer(minLength: m.notchW)
                EqBars(active: np.playing, color: np.accent, scale: 2.0)
                    .frame(width: flank, alignment: .center)
            }
            .padding(.top, 8)
            VStack(spacing: 1) {
                Spacer().frame(height: m.notchH + 2)
                Text(np.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(np.artist).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            .padding(.horizontal, 26)
        }
    }

    private var standard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                topLeft.frame(width: (m.bodyWidth - m.notchW) / 2, alignment: .center)
                Spacer(minLength: m.notchW)
                topRight.frame(width: (m.bodyWidth - m.notchW) / 2, alignment: .center)
            }
            .frame(height: m.notchH)
            bottom
                .padding(.horizontal, 22)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
    @ViewBuilder private var topLeft: some View {
        switch m.transient {
        case .track: ArtView(image: np.artwork, size: 22, radius: 6)
        case .bluetooth(_, _, let kind): Image(systemName: kind).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
        case .timerDone: Image(systemName: "timer").font(.system(size: 16, weight: .semibold)).foregroundStyle(.orange)
        case .codeWaiting: Image(systemName: "exclamationmark.bubble.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.orange)
        case .codeDone: Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.green)
        case .exam: Image(systemName: "graduationcap.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.yellow)
        case .classSession: Image(systemName: "wifi.exclamationmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(.orange)
        case .airdrop: Image(systemName: "airplayaudio").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(red: 0.3, green: 0.65, blue: 1))
        case .call: Image(systemName: "phone.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green)
        default: EmptyView()
        }
    }
    @ViewBuilder private var topRight: some View {
        switch m.transient {
        case .track: EqBars(active: np.playing, color: np.accent)
        case .bluetooth(_, let b, _):
            if let b { HStack(spacing: 4) { Text("\(b)%").font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white); Image(systemName: batterySymbol(b, charging: false)).font(.system(size: 14)).foregroundStyle(b <= 20 ? .red : .green) } }
            else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 15)) }
        case .timerDone: Image(systemName: "bell.fill").font(.system(size: 13)).foregroundStyle(.orange)
        case .codeWaiting: Text("Claude Code").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        case .exam(_, let cuando): Text(cuando.uppercased()).font(.system(size: 11.5, weight: .bold)).foregroundStyle(.yellow)
        case .classSession: Text("Aula").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        case .codeDone(_, let dur): Text(dur).font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.8))
        case .airdrop: Text("AirDrop").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        case .call: Text("Llamada").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        default: EmptyView()
        }
    }
    @ViewBuilder private var bottom: some View {
        switch m.transient {
        case .track:
            VStack(spacing: 1) { Text(np.title).islaTitle(); Text(np.artist).islaSub() }
        case .bluetooth(let n, _, _):
            VStack(spacing: 1) { Text(n).islaTitle(); Text("Conectado").islaSub() }
        case .codeWaiting(let project, let msg):
            VStack(spacing: 6) {
                VStack(spacing: 1) { Text("Claude necesita tu permiso").islaTitle(); Text("\(project) · \(msg)").islaSub() }
                pill("Abrir VS Code", .green) { ClaudeCodeService.openVSCode(); m.collapse() }
            }
        case .exam(let name, let cuando):
            VStack(spacing: 1) { Text("Examen \(cuando)").islaTitle(); Text(name).islaSub() }
        case .classSession(let which):
            VStack(spacing: 1) { Text("Sesión caída: \(which)").islaTitle(); Text("Hay que volver a iniciarla en el servidor").islaSub() }
        case .codeDone(let project, _):
            VStack(spacing: 1) { Text("Claude ha terminado").islaTitle(); Text(project).islaSub() }
        case .airdrop(let id, let who, let what), .call(let id, let who, let what):
            VStack(spacing: 7) {
                VStack(spacing: 1) { Text(who).islaTitle(); Text(what).islaSub() }
                HStack(spacing: 12) {
                    pill("Rechazar", .red) { m.bridgeAction(id, false) }
                    pill(isCall ? "Contestar" : "Aceptar", .green) { m.bridgeAction(id, true) }
                }
            }
        case .timerDone:
            HStack(spacing: 12) {
                Text("Temporizador terminado").islaTitle()
                Button { m.timer.cancel(); m.collapse() } label: {
                    Text("Listo").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 5).background(Color.orange, in: Capsule())
                }.buttonStyle(PressStyle())
            }
        default: EmptyView()
        }
    }
}

// MARK: expandido
struct ExpandedView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var np: NowPlayingService
    let timer: TimerService
    @ObservedObject var battery: BatteryService
    @ObservedObject var claude: ClaudeService
    let code: ClaudeCodeService
    @State private var prefsTick = 0           // se redibuja al cambiar las funciones en Ajustes

    var body: some View {
        let _ = prefsTick
        let flank = (m.bodyWidth - m.notchW) / 2
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 2) { ForEach(TabPrefs.visible()) { t in tabButton(t) } }
                    .padding(.leading, 12).frame(width: flank, alignment: .leading)
                Spacer(minLength: m.notchW)
                HStack(spacing: 9) {
                    Image(systemName: batterySymbol(battery.percent, charging: battery.charging || battery.pluggedIn)).font(.system(size: 14)).foregroundStyle(battery.percent <= 20 && !battery.pluggedIn ? .red : .white.opacity(0.85))
                    Text("\(battery.percent)%").font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                    Button { cycleStyle() } label: { Image(systemName: "circle.lefthalf.filled.righthalf.striped.horizontal").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)) }.buttonStyle(PressStyle()).help("Cambiar el aspecto (Sólido / Cristal / Transparente / Reflejo)")
                    Button { m.openSettings() } label: { Image(systemName: "gearshape.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)) }.buttonStyle(PressStyle())
                }
                .padding(.trailing, 16).frame(width: flank, alignment: .trailing)
            }
            .frame(height: m.notchH)
            Group {
                switch m.tab {
                case .music: MusicView(np: np)
                case .calendar: CalendarView(cal: m.cal)
                case .shelf: ShelfView(shelf: m.shelf)
                case .timer: TimerView(timer: timer)
                case .search: SearchView(m: m, search: m.search)
                case .claude: ClaudeView(m: m, c: claude, v: claude.voice)
                case .code: CodeView(code: code)
                case .classes: ClassesView(c: m.classes)
                }
            }
            .id(m.tab)
            .transition(.islaContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in prefsTick += 1 }
    }

    private func cycleStyle() {
        let order = ["solid", "glass", "clear", "tinted"]
        let cur = UserDefaults.standard.string(forKey: "style") ?? "solid"
        UserDefaults.standard.set(order[((order.firstIndex(of: cur) ?? 0) + 1) % order.count], forKey: "style")
    }
    private func tabButton(_ t: IslandModel.Tab) -> some View {
        Button { m.expand(t) } label: {
            Image(systemName: t.icon).font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(m.tab == t ? .white : .white.opacity(0.45))
                .frame(width: 28, height: 26)
                .background(m.tab == t ? Color.white.opacity(0.16) : .clear, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .help(t.label)
    }
    // (la barra se actualiza sola al tocar Ajustes)
}

// MARK: música
struct MusicView: View {
    @ObservedObject var np: NowPlayingService
    @State private var dragging: Double?

    var body: some View {
        if !np.hasTrack {
            VStack(spacing: 6) {
                Image(systemName: "music.note.list").font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.4))
                Text("No suena nada").islaTitle()
                Text("Pon música o un vídeo y aparecerá aquí").islaSub()
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 16) {
                ArtView(image: np.artwork, size: 100, radius: 16, version: np.artVersion)
                    .shadow(color: np.accent.opacity(0.45), radius: 14, y: 4)
                    .scaleEffect(np.playing ? 1 : 0.92)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: np.playing)
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(np.title.isEmpty ? "Reproduciendo" : np.title).islaTitle()
                        if !np.artist.isEmpty { Text(np.artist).islaSub() }
                    }
                    scrubber
                    HStack(spacing: 30) {
                        Spacer()
                        Button { np.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 17)) }.buttonStyle(PressStyle())
                        Button { np.togglePlay() } label: { Image(systemName: np.playing ? "pause.fill" : "play.fill").font(.system(size: 24)).frame(width: 30) }.buttonStyle(PressStyle())
                        Button { np.next() } label: { Image(systemName: "forward.fill").font(.system(size: 17)) }.buttonStyle(PressStyle())
                        Spacer()
                    }.foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 14).padding(.top, 2)
        }
    }

    private var scrubber: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { _ in
            let el = dragging ?? np.elapsed
            let frac = np.duration > 0 ? el / np.duration : 0
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        if let d = dragging {
                            Capsule().fill(np.accent).frame(width: max(5, g.size.width * (np.duration > 0 ? d / np.duration : 0)))    // mientras arrastras
                        } else {
                            CAProgress(fraction: frac, remaining: max(0, np.duration - el), playing: np.playing, color: np.accent)       // el resto del tiempo: Core Animation
                                .clipShape(Capsule())
                        }
                    }
                    .frame(height: dragging != nil ? 7 : 5)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in if np.duration > 0 { dragging = max(0, min(1, v.location.x / g.size.width)) * np.duration } }
                        .onEnded { v in
                            if np.duration > 0 { np.seek(to: max(0, min(1, v.location.x / g.size.width)) * np.duration) }
                            dragging = nil
                        })
                    .animation(.spring(response: 0.25, dampingFraction: 0.8), value: dragging != nil)
                }
                .frame(height: 12)
                HStack {
                    Text(fmt(el)); Spacer(); Text(np.duration > 0 ? "-" + fmt(max(0, np.duration - el)) : "")
                }
                .font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
            }
        }
    }
    private func fmt(_ t: Double) -> String { let s = Int(t); return String(format: "%d:%02d", s / 60, s % 60) }
}

// MARK: calendario
struct CalendarView: View {
    @ObservedObject var cal: CalendarService
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 0) {
                Text(Date.now.formatted(.dateTime.weekday(.abbreviated)).uppercased().replacingOccurrences(of: ".", with: ""))
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.red)
                Text(Date.now.formatted(.dateTime.day())).font(.system(size: 40, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Text(Date.now.formatted(.dateTime.month(.wide))).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            }.frame(width: 96)
            if cal.denied {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sin acceso al calendario").islaTitle()
                    Text("Actívalo en Ajustes del Sistema › Privacidad › Calendarios").islaSub().lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else if !cal.authorized {
                Button { cal.requestAccess() } label: { Text("Permitir acceso al calendario").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 16).padding(.vertical, 7).background(.white, in: Capsule()) }
                    .buttonStyle(PressStyle()).frame(maxWidth: .infinity)
            } else if cal.events.isEmpty {
                VStack(alignment: .leading, spacing: 4) { Text("Nada pendiente").islaTitle(); Text("No tienes eventos en las próximas 48 h").islaSub() }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(cal.events.prefix(3)) { e in
                        HStack(spacing: 9) {
                            Capsule().fill(e.color).frame(width: 4, height: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(e.allDay ? "Todo el día" : "\(e.start.formatted(.dateTime.hour().minute())) – \(e.end.formatted(.dateTime.hour().minute()))" + (e.start > Date() ? " · " + relative(e.start) : ""))
                                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 14)
    }
    private func relative(_ d: Date) -> String {
        let m = Int(d.timeIntervalSinceNow / 60)
        if m < 1 { return "ahora" }; if m < 60 { return "en \(m) min" }
        let h = m / 60; return h < 24 ? "en \(h) h" : "mañana"
    }
}

// MARK: bandeja
/// La bandeja de la isla: la misma estantería que las flotantes (guarda referencias; mover con «Mover a…», carpetas o arrastrando fuera).
struct ShelfView: View {
    @ObservedObject var shelf: Shelf
    var floatNew: () -> Void = {}
    @State private var targeted = false
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                ItemsAreaCompact(shelf: shelf, targeted: targeted)
            }
            .frame(maxHeight: .infinity)
            InstantActions(shelf: shelf)
            if let m = shelf.message { Text(m).font(.system(size: 11)).foregroundStyle(.green) }
        }
        .padding(.horizontal, 22).padding(.bottom, 14)
        .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: $targeted) { providers in
            ShelfIngest.load(providers) { shelf.add($0) }
            return true
        }
    }
}
struct ItemsAreaCompact: View {
    @ObservedObject var shelf: Shelf
    var targeted: Bool
    var body: some View {
        ZStack {
            if shelf.items.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 22, weight: .light)).foregroundStyle(.white.opacity(0.55))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Arrastra archivos hacia el notch").islaSub()
                        Text("o agita el ratón mientras arrastras: sale una estantería flotante").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(shelf.items, id: \.self) { ShelfTile(shelf: shelf, url: $0) } }.padding(.vertical, 2) }
                    if shelf.items.count > 1 { MultiDragHandle(urls: shelf.items).frame(width: 60, height: 70) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(targeted ? 0.2 : 0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.6 : 0.16), style: StrokeStyle(lineWidth: 1.3, dash: shelf.items.isEmpty ? [6, 5] : [])))
    }
}

// MARK: temporizador
struct TimerView: View {
    @ObservedObject var timer: TimerService
    var body: some View {
        Group {
            if timer.active {
                HStack(spacing: 22) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.15), lineWidth: 7)
                        Circle().trim(from: 0, to: max(0.002, 1 - timer.progress)).stroke(Color.orange, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(TimerService.format(timer.remaining)).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                    }
                    .frame(width: 104, height: 104)
                    VStack(spacing: 12) {
                        Button { timer.running ? timer.pause() : timer.resume() } label: { Image(systemName: timer.running ? "pause.fill" : "play.fill").font(.system(size: 18)).frame(width: 54, height: 40).background(.orange.opacity(0.9), in: Capsule()).foregroundStyle(.black) }.buttonStyle(PressStyle())
                        Button { timer.cancel() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 54, height: 34).background(.white.opacity(0.14), in: Capsule()).foregroundStyle(.white) }.buttonStyle(PressStyle())
                    }
                }
            } else {
                VStack(spacing: 11) {
                    Text("Empezar un temporizador").islaSub()
                    HStack(spacing: 8) { ForEach([1, 5, 10, 15], id: \.self) { chip($0) } }
                    HStack(spacing: 8) { ForEach([25, 30, 45, 60], id: \.self) { chip($0) } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 12)
    }
    private func chip(_ min: Int) -> some View {
        Button { timer.start(minutes: Double(min)) } label: {
            Text(min >= 60 ? "1 h" : "\(min) min").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 74, height: 30).background(.white.opacity(0.13), in: Capsule())
        }.buttonStyle(PressStyle())
    }
}

// MARK: búsqueda (Spotlight)
struct SearchView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var search: SpotlightService
    @FocusState private var focused: Bool
    @State private var sel = 0

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                TextField("Buscar apps y archivos", text: $search.query)
                    .textFieldStyle(.plain).font(.system(size: 16)).foregroundStyle(.white).focused($focused)
                    .onSubmit { open(sel) }
                    .onKeyPress(.downArrow) { sel = min(sel + 1, max(0, search.hits.count - 1)); return .handled }
                    .onKeyPress(.upArrow) { sel = max(sel - 1, 0); return .handled }
                    .onKeyPress(.escape) { m.collapse(); return .handled }
            }
            .padding(.horizontal, 14).frame(height: 38).background(.white.opacity(0.12), in: Capsule())
            ForEach(Array(search.hits.enumerated()), id: \.element.id) { i, h in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: h.path)).resizable().frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(h.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(h.isApp ? "Aplicación" : (h.path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(i == sel ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle()).onTapGesture { open(i) }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .onAppear { m.focusSearch(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { focused = true } }
        .onChange(of: search.hits) { _, h in m.searchRows = h.count; sel = 0 }
    }
    private func open(_ i: Int) {
        guard i < search.hits.count else { return }
        search.open(search.hits[i]); search.reset(); m.collapse()
    }
}

// MARK: soltar archivos
struct DropView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: m.notchH)
            HStack(spacing: 14) {
                zone(1, "tray.and.arrow.down.fill", "Bandeja")
                zone(2, "airplayaudio", "AirDrop")
            }
            .padding(.horizontal, 22).padding(.bottom, 16).padding(.top, 6)
        }
    }
    private func zone(_ id: Int, _ icon: String, _ title: String) -> some View {
        let on = m.dropHover == id
        return VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium))
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(on ? Color.black : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(on ? Color.white : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(on ? 0 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .scaleEffect(on ? 1.03 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: on)
        .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: Binding(get: { m.dropHover == id }, set: { m.dropHover = $0 ? id : (m.dropHover == id ? 0 : m.dropHover) })) { providers in
            handle(providers, id); return true
        }
    }
    private func handle(_ providers: [NSItemProvider], _ zone: Int) {
        ShelfIngest.load(providers) { urls in
            if zone == 1 { m.shelf.add(urls); m.expand(.shelf) } else { Shelf.airDrop(urls); m.collapse() }
        }
    }
}

// MARK: Claude por voz
struct ClaudeView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var c: ClaudeService
    @ObservedObject var v: VoiceService
    @AppStorage("claudeSpeak") private var speak = true
    @State private var draft = ""
    @FocusState private var focused: Bool
    private let coral = Color(red: 1, green: 0.55, blue: 0.4)

    var body: some View {
        HStack(spacing: 20) {
            mic
            VStack(alignment: .leading, spacing: 6) {
                text
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    Spacer()
                    smallButton(speak ? "speaker.wave.2.fill" : "speaker.slash.fill", help: speak ? "Hablar las respuestas (cuando se pregunta por voz): sí" : "Hablar las respuestas: no") { speak.toggle() }
                    if !c.answer.isEmpty && c.phase == .idle { smallButton("play.fill", help: "Escuchar otra vez") { c.replay() } }
                    smallButton("plus.bubble", help: "Nueva conversación") { c.newConversation() }
                }
                inputRow
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 24).padding(.bottom, 14).padding(.top, 4)
        .onChange(of: focused) { _, f in m.claudeTyping = f || !draft.isEmpty; if f { m.focusSearch() } }
        .onChange(of: draft) { _, d in m.claudeTyping = focused || !d.isEmpty }
        .onDisappear { m.claudeTyping = false }
    }

    /// Escribir a Claude: la segunda opción cuando no se puede hablar. Enter envía; Esc cierra.
    private var inputRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
            TextField("Escribe a Claude…", text: $draft)
                .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(.white)
                .focused($focused)
                .onSubmit { send() }
                .onKeyPress(.escape) { if draft.isEmpty { m.collapse() } else { draft = "" }; return .handled }
            Button { send() } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 22)).foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty ? Color.white.opacity(0.25) : coral)
            }
            .buttonStyle(PressStyle()).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 34)
        .background(.white.opacity(0.12), in: Capsule())
    }
    private func send() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        draft = ""
        c.send(typed: t)
    }

    private var mic: some View {
        Button { c.toggle() } label: {
            ZStack {
                if c.phase == .listening {
                    Circle().fill(coral.opacity(0.22)).frame(width: 96, height: 96).scaleEffect(1 + CGFloat(v.level) * 0.35)
                        .animation(.easeOut(duration: 0.12), value: v.level)
                }
                Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.45), Color(red: 0.93, green: 0.35, blue: 0.3)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 74, height: 74)
                    .shadow(color: coral.opacity(0.5), radius: 12, y: 3)
                switch c.phase {
                case .idle: Image(systemName: "mic.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                case .listening: Image(systemName: "waveform").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white).symbolEffect(.variableColor.iterative)
                case .thinking: ProgressView().controlSize(.regular).tint(.white)
                case .speaking: Image(systemName: "speaker.wave.3.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white).symbolEffect(.variableColor.iterative)
                }
            }
            .frame(width: 100, height: 100)
        }
        .buttonStyle(PressStyle())
        .help("Un toque: hablar. Otro toque: enviar. Control+Opción+C desde cualquier sitio")
    }

    @ViewBuilder private var text: some View {
        if let e = c.error {
            Text(e).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5)).lineLimit(4)
        } else {
            switch c.phase {
            case .listening:
                Text(v.transcript.isEmpty ? "Te escucho…" : v.transcript).islaTitle().lineLimit(3)
                Text("Habla y haré una pausa para enviar").islaSub()
            case .thinking:
                if !c.transcript.isEmpty { Text("“\(c.transcript)”").islaSub() }
                if !c.answer.isEmpty { Text(c.answer).font(.system(size: 14)).foregroundStyle(.white).lineLimit(3) }
                Text(c.status.isEmpty ? "Pensando…" : c.status).font(.system(size: 13, weight: .medium)).foregroundStyle(coral)
            default:
                if c.answer.isEmpty {
                    Text("Pregúntale a Claude").islaTitle()
                    Text("Habla con el micro (Control+Opción+C) o escribe abajo.").islaSub().lineLimit(2)
                } else {
                    if !c.transcript.isEmpty { Text("“\(c.transcript)”").islaSub() }
                    ScrollView(.vertical, showsIndicators: false) { Text(c.answer).font(.system(size: 14)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
    }

    private func smallButton(_ icon: String, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)) }.buttonStyle(PressStyle()).help(help)
    }
}

/// Modo «Reflejo»: la isla se ve como la portada (desenfocada) y, al cambiar de canción, un color se funde con el otro.
struct ReflectionBackdrop: View {
    @ObservedObject var np: NowPlayingService
    var body: some View {
        ZStack {
            Rectangle().fill(np.accent.opacity(0.55))           // color de base (también se anima)
            CrossfadeImage(image: np.backdrop, version: np.artVersion, duration: 1.1).opacity(0.85)
            Color.black.opacity(0.22)                            // para que el texto blanco se lea sobre cualquier portada
        }
        .clipped()
    }
}

/// Desenfoque de lo que hay DETRÁS de la ventana (el de la barra de menús y los menús de macOS).
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.material = material
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

// MARK: Claude Code (sesiones en vivo)
struct CodeView: View {
    @ObservedObject var code: ClaudeCodeService
    var body: some View {
        VStack(spacing: 6) {
            if code.sessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.4))
                    Text("Sin sesiones de Claude Code").islaTitle()
                    Text("Cuando uses Claude Code en VS Code o en Terminal aparecerá aquí").islaSub()
                    if !CodeHooks.installed { Text("Falta conectarlo: Ajustes › Claude Code › Conectar").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.orange) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) { ForEach(code.sessions) { row($0) } }
                }
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 14)
    }
    private func row(_ s: ClaudeCodeService.Session) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill((s.state == .waiting ? Color.orange : s.state == .working ? Color(red: 1, green: 0.55, blue: 0.4) : Color.green).opacity(0.2)).frame(width: 34, height: 34)
                Image(systemName: s.state == .waiting ? "exclamationmark.bubble.fill" : s.state == .working ? "ellipsis" : "checkmark")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(s.state == .waiting ? .orange : s.state == .working ? Color(red: 1, green: 0.55, blue: 0.4) : .green)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(s.project).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(s.state == .waiting ? "Necesita permiso · \(s.message)" : s.state == .working ? (s.tool.isEmpty ? "Trabajando…" : "Usando \(s.tool)") : "Terminada")
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(ClaudeCodeService.format((s.finished ?? Date()).timeIntervalSince(s.start))).font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(.horizontal, 10).frame(height: 46)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { ClaudeCodeService.openVSCode() }
    }
}

/// Estado de la conexión con Claude Code (hooks) y botón para conectarla.
enum CodeHooks {
    static var installed: Bool {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + "/.claude/settings.json")), let s = String(data: d, encoding: .utf8) else { return false }
        return s.contains("isla_claude_evento.sh")
    }
    static func run(_ action: String) {
        guard let py = Bundle.main.url(forResource: "instalar_hooks_claude", withExtension: "py") else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); p.arguments = [py.path, action]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }
}

// MARK: Clases
struct ClassesView: View {
    @ObservedObject var c: ClassesService
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("EXÁMENES").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.yellow.opacity(0.9))
                if !c.configured { Text("Función opcional sin configurar. Mira «Clases» en el README (~/.config/isla/clases.json).").islaSub().lineLimit(3) }
                else if c.exams.isEmpty { Text(c.loaded ? "Sin exámenes próximos" : (c.error ?? "Cargando…")).islaSub() }
                ForEach(c.exams.prefix(3)) { e in
                    HStack(spacing: 8) {
                        Text(e.days == 0 ? "HOY" : e.days == 1 ? "1 d" : "\(e.days) d").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(e.days <= 1 ? Color.red : e.days <= 3 ? .orange : .white).frame(width: 40, alignment: .leading)
                        Text(e.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    }
                }
                if !c.sessionsDown.isEmpty { Label("Sesión caída: " + c.sessionsDown.joined(separator: ", "), systemImage: "wifi.exclamationmark").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.orange).padding(.top, 4) }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 6) {
                Text("TAREAS · 7 DÍAS").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                if c.tasks.isEmpty { Text(c.loaded ? "Nada pendiente" : "").islaSub() }
                ForEach(c.tasks.prefix(4)) { t in
                    HStack(spacing: 8) {
                        Circle().fill(t.due.timeIntervalSinceNow < 0 ? Color.red : t.due.timeIntervalSinceNow < 86400 ? .orange : .green).frame(width: 7, height: 7)
                        Text(t.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(t.due.formatted(.dateTime.weekday(.abbreviated).day())).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    }
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 26).padding(.bottom, 14)
        .onAppear { c.refresh() }
    }
}
