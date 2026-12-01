import AppKit
import SwiftUI
import Carbon.HIToolbox

var hotKeyHandler: ((UInt32) -> Void)?

final class AppDelegate: NSObject, NSApplicationDelegate {
    let island = IslandController()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyRef2: EventHotKeyRef?
    private var shelfKeys: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        Pref.register()
        LoginItem.set(false)                                              // el elemento de inicio de sesión se sustituye por el servicio vigilado
        if Pref.bool("keepAlive") && !KeepAlive.underLaunchd { KeepAlive.enable(); return }      // se relanza bajo el servicio de macOS (siempre abierta)
        let me = Bundle.main.bundleIdentifier ?? ""
        if NSRunningApplication.runningApplications(withBundleIdentifier: me).count > 1 { NSApp.terminate(nil); return }   // ya hay una isla abierta
        let k = Process(); k.executableURL = URL(fileURLWithPath: "/usr/bin/pkill"); k.arguments = ["-f", "libisla_mr.dylib"]   // restos de una ejecución anterior
        try? k.run(); k.waitUntilExit()
        island.m.openSettings = { [weak self] in self?.showSettings() }
        if !UserDefaults.standard.bool(forKey: "styleMigrated") { UserDefaults.standard.set("glass", forKey: "style"); UserDefaults.standard.set(true, forKey: "styleMigrated") }
        island.start()
        updateStatusItem()
        registerHotKey()

    }

    func applicationWillTerminate(_ n: Notification) { island.stop() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }

    // MARK: barra de menús
    func updateStatusItem() {
        if Pref.bool("showStatusIcon") {
            if statusItem == nil {
                let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                s.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Isla")
                let menu = NSMenu()
                menu.addItem(withTitle: "Abrir la isla", action: #selector(openIsland), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Buscar…", action: #selector(openSearch), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Nueva estantería", action: #selector(newShelf), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Estantería del portapapeles", action: #selector(clipShelf), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Reabrir la última estantería", action: #selector(reopenShelf), keyEquivalent: "").target = self
                menu.addItem(.separator())
                menu.addItem(withTitle: "Ajustes…", action: #selector(settingsAction), keyEquivalent: ",").target = self
                menu.addItem(.separator())
                menu.addItem(withTitle: "Reiniciar Isla", action: #selector(quit), keyEquivalent: "").target = self
                s.menu = menu
                statusItem = s
            }
        } else if let s = statusItem { NSStatusBar.system.removeStatusItem(s); statusItem = nil }
    }
    @objc private func openIsland() { island.expand(nil) }
    @objc private func newShelf() { island.newShelfAtCursor() }
    @objc private func clipShelf() { island.clipboardShelf() }
    @objc private func reopenShelf() { island.reopenShelf() }
    @objc private func openSearch() { island.expand(.search) }
    @objc private func settingsAction() { showSettings() }
    @objc private func quit() { KeepAlive.restart() }

    func showSettings() {
        if settingsWindow == nil {
            let v = SettingsView(onChange: { [weak self] in self?.updateStatusItem(); self?.island.updateScreenshotWatch(); self?.island.hud.stop(); self?.island.hud.start() })
            let w = NSWindow(contentViewController: NSHostingController(rootView: v))
            w.title = "Isla — Ajustes"
            w.styleMask = [.titled, .closable, .resizable]
            w.setContentSize(NSSize(width: 520, height: 620))
            w.contentMinSize = NSSize(width: 480, height: 420)
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: atajos globales (Carbono: no piden permisos)
    private func registerHotKey() {
        hotKeyHandler = { [weak self] id in
            switch id {
            case 1: self?.island.toggleSearch()
            case 2: self?.island.toggleClaude()
            case 3: self?.island.newShelfAtCursor()       // ⌥⇧Espacio: estantería nueva
            case 4: self?.island.clipboardShelf()         // ⌥⇧A: estantería del portapapeles
            case 5: self?.island.reopenShelf()            // ⌥⇧R: reabrir la última
            case 6: self?.island.cycleShelves()           // ⌥⇧S: siguiente estantería
            case 7: self?.island.toggleShelves()          // ⌥⇧D: ocultar/mostrar todas
            default: break
            }
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var hk = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            hotKeyHandler?(hk.id); return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x49534C41), id: 1), GetApplicationEventTarget(), 0, &hotKeyRef)
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x49534C41), id: 2), GetApplicationEventTarget(), 0, &hotKeyRef2)
        // mismos atajos que Dropover (⌥⇧): si Dropover sigue abierto, macOS no deja registrarlos dos veces
        for (i, key) in [(3, kVK_Space), (4, kVK_ANSI_A), (5, kVK_ANSI_R), (6, kVK_ANSI_S), (7, kVK_ANSI_D)] {
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(UInt32(key), UInt32(optionKey | shiftKey), EventHotKeyID(signature: OSType(0x49534C41), id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
            if st != noErr { NSLog("Isla: atajo de estantería \(i) no disponible (¿Dropover abierto?)") }
            shelfKeys.append(ref)
        }
    }
}
