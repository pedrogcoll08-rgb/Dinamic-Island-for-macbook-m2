import Foundation

/// Ajustes (UserDefaults). Las vistas usan @AppStorage con estas mismas claves.
enum Pref {
    static let defaults: [String: Any] = [
        "nowPlaying": true, "peekOnTrack": true, "battery": true, "bluetooth": true, "hud": true,
        "calendar": true, "shelf": true, "unlock": true, "haptics": true, "hoverOpen": true,
        "showStatusIcon": true, "hoverDelay": 0.15, "replaceHUD": false, "launchAtLogin": true, "keepAlive": true,
        "focus": true, "classes": true, "codeLive": true, "codeMinSecs": 20.0, "shelfShake": true, "shelfShift": true, "shelfScreens": false, "shelfCopy": false, "bridge": true, "style": "glass", "claudeSpeak": true, "claudeActions": false, "claudeModel": "sonnet",
    ]
    static func register() { UserDefaults.standard.register(defaults: defaults) }
    static func bool(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    static func double(_ k: String) -> Double { UserDefaults.standard.double(forKey: k) }
}

/// Qué funciones (pestañas) tiene la barra y en qué orden. Se activan/desactivan desde Ajustes › Funciones de la barra.
enum TabPrefs {
    private static let orderKey = "tabOrder"
    static func ordered() -> [IslandModel.Tab] {
        let saved = (UserDefaults.standard.string(forKey: orderKey) ?? "").split(separator: ",").compactMap { IslandModel.Tab(rawValue: String($0)) }
        var out: [IslandModel.Tab] = []
        for t in saved where !out.contains(t) { out.append(t) }
        for t in IslandModel.Tab.allCases where !out.contains(t) { out.append(t) }       // las funciones nuevas se añaden al final
        return out
    }
    static func setOrder(_ o: [IslandModel.Tab]) { UserDefaults.standard.set(o.map(\.rawValue).joined(separator: ","), forKey: orderKey) }
    static func isOn(_ t: IslandModel.Tab) -> Bool {
        if let v = UserDefaults.standard.object(forKey: "tab_" + t.rawValue) as? Bool { return v }
        return t == .classes ? FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.config/isla/clases.json") : true      // «Clases» solo si está configurada
    }
    /// Las funciones que además tienen avisos/actividad propia se apagan o encienden juntas.
    static let liveKey: [IslandModel.Tab: String] = [.music: "nowPlaying", .code: "codeLive", .classes: "classes"]
    static func set(_ t: IslandModel.Tab, _ on: Bool) {
        if !on && visible().count <= 1 && isOn(t) { return }                              // siempre queda al menos una
        UserDefaults.standard.set(on, forKey: "tab_" + t.rawValue)
        if let k = liveKey[t] { UserDefaults.standard.set(on, forKey: k) }
    }
    static func visible() -> [IslandModel.Tab] { ordered().filter { isOn($0) } }
}
