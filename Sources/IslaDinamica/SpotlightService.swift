import AppKit

/// Búsqueda de apps y archivos (Spotlight) dentro de la isla.
final class SpotlightService: ObservableObject {
    struct Hit: Identifiable, Equatable { let id = UUID(); let name: String; let path: String; let isApp: Bool }
    @Published var hits: [Hit] = []
    @Published var query = "" { didSet { run() } }
    private var mq: NSMetadataQuery?
    private var obs: NSObjectProtocol?

    private func run() {
        mq?.stop(); mq = nil
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { hits = []; return }
        let m = NSMetadataQuery()
        m.predicate = NSPredicate(format: "kMDItemDisplayName CONTAINS[cd] %@", q)
        m.searchScopes = ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory()]
        m.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        obs = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: m, queue: .main) { [weak self, weak m] _ in
            guard let self, let m else { return }
            m.disableUpdates()
            var apps: [Hit] = [], files: [Hit] = []
            for case let item as NSMetadataItem in m.results {
                guard let path = item.value(forAttribute: kMDItemPath as String) as? String else { continue }
                let isApp = path.hasSuffix(".app")
                if !isApp && path.contains("/Library/") { continue }
                let name = (item.value(forAttribute: kMDItemDisplayName as String) as? String) ?? (path as NSString).lastPathComponent
                let hit = Hit(name: name.replacingOccurrences(of: ".app", with: ""), path: path, isApp: isApp)
                if isApp { apps.append(hit) } else { files.append(hit) }
                if apps.count + files.count >= 40 { break }
            }
            let lq = q.lowercased()
            apps.sort { ($0.name.lowercased().hasPrefix(lq) ? 0 : 1) < ($1.name.lowercased().hasPrefix(lq) ? 0 : 1) }
            self.hits = Array((apps + files).prefix(6))
            m.stop()
        }
        mq = m
        m.start()
    }
    func open(_ h: Hit) { NSWorkspace.shared.open(URL(fileURLWithPath: h.path)) }
    func reset() { query = ""; hits = [] }
}
