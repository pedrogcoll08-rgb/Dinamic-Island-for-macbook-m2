import AppKit

/// Mantiene Isla SIEMPRE abierta: un LaunchAgent de macOS que la arranca al iniciar sesión y la vuelve a abrir si se cierra o falla.
/// (Un «elemento de inicio de sesión» solo la abre al entrar; este además la vigila.)
enum KeepAlive {
    static var label: String { (Bundle.main.bundleIdentifier ?? "com.isladinamica.app") + ".keepalive" }
    static var plistURL: URL { URL(fileURLWithPath: NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist") }
    static var installed: Bool { FileManager.default.fileExists(atPath: plistURL.path) }
    /// ¿Este proceso lo ha arrancado ya el LaunchAgent?
    static var underLaunchd: Bool { ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label }

    private static func writePlist() {
        guard let exe = Bundle.main.executablePath else { return }
        let d: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],            // si se cierra a la fuerza o falla, vuelve a abrirse; si se cierra con normalidad (Ajustes › apagar), no
            "ProcessType": "Interactive",
            "ThrottleInterval": 5,
            "LimitLoadToSessionType": "Aqua",
        ]
        try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        (d as NSDictionary).write(to: plistURL, atomically: true)
    }

    /// Activa el servicio. Si esta copia no la ha arrancado el servicio, se cierra y el servicio la abre (así queda vigilada desde ya).
    static func enable() {
        writePlist()
        guard !underLaunchd else { return }
        let uid = getuid()
        let sh = Process()
        sh.executableURL = URL(fileURLWithPath: "/bin/sh")
        sh.arguments = ["-c", "sleep 1.2; launchctl bootout gui/\(uid)/\(label) 2>/dev/null; launchctl bootstrap gui/\(uid) '\(plistURL.path)'"]
        try? sh.run()                                          // sigue vivo aunque esta copia termine
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
    }

    static func disable() {
        let sh = Process()
        sh.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        sh.arguments = ["bootout", "gui/\(getuid())/\(label)"]
        try? sh.run(); sh.waitUntilExit()
        try? FileManager.default.removeItem(at: plistURL)
    }

    /// Reinicia la isla (el servicio la vuelve a abrir).
    static func restart() {
        if underLaunchd { exit(1) } else { enable() }
    }
}
