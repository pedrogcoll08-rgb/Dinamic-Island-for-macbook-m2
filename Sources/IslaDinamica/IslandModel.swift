import SwiftUI

/// Estado de la isla: qué se ve (fase), cuánto mide y qué actividad transitoria hay.
final class IslandModel: ObservableObject {
    enum Phase: Equatable { case idle, compact, hud, peek, expanded, drop }
    enum Tab: String, CaseIterable, Identifiable {
        case music, calendar, shelf, timer, search, claude, code, classes
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .music: return "music.note"
            case .calendar: return "calendar"
            case .shelf: return "tray.full.fill"
            case .timer: return "timer"
            case .search: return "magnifyingglass"
            case .claude: return "sparkles"
            case .code: return "chevron.left.forwardslash.chevron.right"
            case .classes: return "graduationcap.fill"
            }
        }
        var label: String {
            switch self {
            case .music: return "Música"
            case .calendar: return "Calendario"
            case .shelf: return "Bandeja"
            case .timer: return "Temporizador"
            case .search: return "Buscar"
            case .claude: return "Claude"
            case .code: return "Claude Code"
            case .classes: return "Clases"
            }
        }
    }
    enum Transient: Equatable {
        case volume(Float, Bool)
        case brightness(Float)
        case charging(Int, Bool)
        case lowBattery(Int)
        case unlock
        case focus(Bool)
        case bluetooth(String, Int?, String)
        case track
        case airdrop(String, String, String)      // id, quién, qué
        case call(String, String, String)
        case codeWaiting(String, String)          // proyecto, mensaje
        case codeDone(String, String)             // proyecto, duración
        case exam(String, String)                 // nombre, cuándo
        case classSession(String)
        case timerDone
        var isHUD: Bool {
            switch self {
            case .volume, .brightness, .charging, .lowBattery, .unlock, .focus: return true
            default: return false
            }
        }
    }

    @Published var phase: Phase = .idle
    @Published var tab: Tab = .music
    @Published var transient: Transient?
    @Published var notchW: CGFloat = 179
    @Published var notchH: CGFloat = 32
    @Published var searchRows = 0
    @Published var claudeTyping = false      // se está escribiendo a Claude (la isla no se cierra sola)
    @Published var dropHover: Int = 0          // 0 ninguno, 1 bandeja, 2 AirDrop

    let np = NowPlayingService()
    let battery = BatteryService()
    let timer = TimerService()
    let shelf = Shelf(persistKey: "shelfItems")        // la bandeja de la isla (pestaña Bandeja y arrastre al notch)
    let search = SpotlightService()
    let cal = CalendarService()
    let claude = ClaudeService()
    let code = ClaudeCodeService()
    let classes = ClassesService()

    // callbacks que rellena el controlador
    var expand: (Tab?) -> Void = { _ in }
    var collapse: () -> Void = {}
    var openSettings: () -> Void = {}
    var focusSearch: () -> Void = {}
    var bridgeAction: (String, _ accept: Bool) -> Void = { _, _ in }

    static let flare: CGFloat = 7
    let ear: CGFloat = 44

    /// Ancho del cuerpo negro (sin las aletas del borde superior).
    var bodyWidth: CGFloat {
        switch phase {
        case .idle: return notchW
        case .compact: return notchW + ear * 2
        case .hud: return notchW + 86 * 2
        case .peek:
            switch transient { case .track, .codeWaiting, .codeDone, .exam, .classSession: return 440; default: return 392 }
        case .expanded: return 700
        case .drop: return 540
        }
    }
    var size: CGSize {
        let w = bodyWidth + Self.flare * 2
        switch phase {
        case .idle, .compact, .hud: return CGSize(width: w, height: notchH)
        case .peek:
            switch transient {
            case .airdrop, .call: return CGSize(width: w, height: notchH + 104)
            case .timerDone: return CGSize(width: w, height: notchH + 62)
            case .track: return CGSize(width: w, height: notchH + 66)
            case .codeWaiting: return CGSize(width: w, height: notchH + 92)
            case .codeDone: return CGSize(width: w, height: notchH + 58)
            case .exam, .classSession: return CGSize(width: w, height: notchH + 60)
            default: return CGSize(width: w, height: notchH + 54)
            }
        case .expanded:
            if tab == .claude { return CGSize(width: w, height: notchH + 186) }
            if tab == .shelf { return CGSize(width: w, height: notchH + 222) }
            if tab == .search { return CGSize(width: w, height: notchH + 70 + CGFloat(searchRows) * 40) }
            return CGSize(width: w, height: notchH + 152)
        case .drop: return CGSize(width: w, height: notchH + 112)
        }
    }
    var bottomRadius: CGFloat {
        switch phase {
        case .idle, .compact, .hud: return 11
        case .peek: return 24
        case .expanded, .drop: return 30
        }
    }
}
