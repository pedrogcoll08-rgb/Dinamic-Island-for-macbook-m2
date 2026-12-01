import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage("nowPlaying") private var nowPlaying = true
    @AppStorage("peekOnTrack") private var peekOnTrack = true
    @AppStorage("battery") private var battery = true
    @AppStorage("bluetooth") private var bluetooth = true
    @AppStorage("hud") private var hud = true
    @AppStorage("replaceHUD") private var replaceHUD = false
    @AppStorage("shelf") private var shelf = true
    @AppStorage("unlock") private var unlock = true
    @AppStorage("focus") private var focus = true
    @AppStorage("codeLive") private var codeLive = true
    @AppStorage("codeMinSecs") private var codeMinSecs = 20.0
    @State private var hooksOk = CodeHooks.installed
    @State private var order = TabPrefs.ordered()
    @State private var tick = 0
    @AppStorage("shelfShake") private var shelfShake = true
    @AppStorage("shelfShift") private var shelfShift = true
    @AppStorage("shelfScreens") private var shelfScreens = false
    @AppStorage("bridge") private var bridge = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("hoverOpen") private var hoverOpen = true
    @AppStorage("hoverDelay") private var hoverDelay = 0.15
    @AppStorage("showStatusIcon") private var showStatusIcon = true
    @AppStorage("style") private var style = "glass"
    @AppStorage("claudeSpeak") private var claudeSpeak = true
    @AppStorage("claudeActions") private var claudeActions = false
    @AppStorage("claudeModel") private var claudeModel = "sonnet"
    @AppStorage("keepAlive") private var keepAlive = true
    var onChange: () -> Void = {}

    var body: some View {
        Form {
            Section("Funciones de la barra") {
                ForEach(order) { t in
                    HStack(spacing: 10) {
                        Image(systemName: t.icon).frame(width: 22).foregroundStyle(.secondary)
                        Text(t.label)
                        Spacer()
                        Button { move(t, -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless).disabled(order.first == t)
                        Button { move(t, 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless).disabled(order.last == t)
                        Toggle("", isOn: Binding(get: { _ = tick; return TabPrefs.isOn(t) }, set: { TabPrefs.set(t, $0); tick += 1 })).labelsHidden().toggleStyle(.switch)
                    }
                }
                Text("Quita o añade funciones de la barra de la isla y cámbialas de orden con las flechas. Quitar una función también apaga sus avisos (música, Claude Code, clases) y su atajo (búsqueda, Claude).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Aspecto") {
                Picker("Estilo de la isla", selection: $style) {
                    Text("Sólido").tag("solid")
                    Text("Cristal").tag("glass")
                    Text("Transparente").tag("clear")
                    Text("Reflejo").tag("tinted")
                }.pickerStyle(.segmented)
                Text("Sólido es negro como el notch. Cristal, Transparente y Reflejo usan Liquid Glass de macOS 26 al desplegarse; el Reflejo muestra la isla como la portada y la funde con la siguiente al cambiar de canción.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Comportamiento") {
                Toggle("Abrir al pasar el cursor por el notch", isOn: $hoverOpen)
                if hoverOpen { Slider(value: $hoverDelay, in: 0.05...0.6) { Text("Retardo") } }
                Toggle("Vibración háptica en el trackpad", isOn: $haptics)
                Toggle("Abrir al iniciar el Mac y mantener Isla siempre abierta", isOn: $keepAlive).onChange(of: keepAlive) { _, v in if v { KeepAlive.enable() } else { KeepAlive.disable() } }
                Text("Si se cierra o falla, macOS la vuelve a abrir sola. Para cerrarla del todo, apaga este interruptor y ciérrala.").font(.footnote).foregroundStyle(.secondary)
                Toggle("Icono en la barra de menús", isOn: $showStatusIcon).onChange(of: showStatusIcon) { _, _ in onChange() }
            }
            Section("Actividades") {
                Toggle("Música y vídeo (Reproduciendo ahora)", isOn: $nowPlaying)
                Toggle("Mostrar la canción al cambiar", isOn: $peekOnTrack)
                Toggle("Cargador y batería baja", isOn: $battery)
                Toggle("Auriculares y accesorios Bluetooth", isOn: $bluetooth)
                Toggle("Volumen y brillo", isOn: $hud)
                Toggle("Modo Concentración", isOn: $focus)
                Toggle("Animación al desbloquear / abrir el Mac", isOn: $unlock)
                Toggle("Bandeja de archivos y AirDrop", isOn: $shelf)
            }
            Section("Claude Code en el notch") {
                Toggle("Mostrar cuando Claude Code trabaja, termina o pide permiso", isOn: $codeLive)
                HStack {
                    Text(hooksOk ? "Conectado con Claude Code ✓" : "Sin conectar con Claude Code").foregroundStyle(hooksOk ? .green : .orange)
                    Spacer()
                    Button(hooksOk ? "Desconectar" : "Conectar") { CodeHooks.run(hooksOk ? "desinstalar" : "instalar"); hooksOk = CodeHooks.installed }
                }
                Stepper("Avisar al terminar si tardó más de \(Int(codeMinSecs)) s", value: $codeMinSecs, in: 0...300, step: 5)
                Text("Conectar añade unos avisos a ~/.claude/settings.json (sin tocar los que ya tienes; copia en settings.json.isla_copia). Valen para VS Code y Terminal. Las sesiones que ya estén abiertas no los verán hasta reiniciarlas.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Estanterías (como Dropover)") {
                Toggle("Abrir una estantería al agitar el ratón mientras arrastras un archivo", isOn: $shelfShake)
                Toggle("…o al arrastrar con Mayúsculas pulsada", isOn: $shelfShift)
                Toggle("Estantería nueva con cada captura de pantalla", isOn: $shelfScreens).onChange(of: shelfScreens) { _, _ in onChange() }
                Text("Atajos: ⌥⇧Espacio estantería nueva · ⌥⇧A del portapapeles · ⌥⇧R reabrir la última · ⌥⇧S siguiente · ⌥⇧D ocultar/mostrar todas. Dentro: Espacio = Quick Look, ⌫ quitar, ⌘V pegar, ⌘C copiar, ⌘W cerrar, ⌃⌥W cerrar todas. Soltar NO mueve nada: el archivo solo se mueve al arrastrarlo fuera o con Mover a…")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("AirDrop y llamadas del iPhone") {
                Toggle("Mostrar AirDrop y llamadas en la isla (Aceptar / Rechazar / Contestar)", isOn: $bridge)
                HStack {
                    Text(NotificationBridge.trusted ? "Permiso de Accesibilidad concedido ✓" : "Falta el permiso de Accesibilidad").foregroundStyle(NotificationBridge.trusted ? .green : .orange)
                    Spacer()
                    if !NotificationBridge.trusted { Button("Concederlo…") { NotificationBridge.requestTrust() } }
                }
                Text("macOS no deja a una app aceptar AirDrop ni contestar llamadas por su cuenta: Isla lee el aviso de macOS y pulsa el botón por ti. Para eso necesita Accesibilidad (Ajustes del Sistema › Privacidad y seguridad › Accesibilidad › Isla).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Volumen y brillo") {
                Toggle("Ocultar el indicador gris de macOS", isOn: $replaceHUD).onChange(of: replaceHUD) { _, v in
                    if v && !SystemHUDService.trusted { SystemHUDService.requestTrust() }
                    onChange()
                }
                Text("Necesita el permiso de Accesibilidad (Ajustes del Sistema › Privacidad y seguridad). Sin él, la isla muestra el volumen y el brillo junto al indicador de macOS.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Claude por voz") {
                Picker("Modelo", selection: $claudeModel) {
                    Text("Sonnet (rápido)").tag("sonnet"); Text("Opus (más listo)").tag("opus"); Text("Haiku (el más rápido)").tag("haiku"); Text("El de Claude Code").tag("auto")
                }
                Toggle("Hablar las respuestas", isOn: $claudeSpeak)
                Toggle("Dejar que Claude actúe (editar archivos y ejecutar comandos)", isOn: $claudeActions)
                Text("Apagado, Claude solo lee archivos y busca en la web. Encendido puede cambiar cosas en tu Mac sin preguntar: ten cuidado con lo que dictas.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Atajos") {
                Text("Control + Opción + Espacio: búsqueda en la isla.").foregroundStyle(.secondary)
                Text("Control + Opción + C: hablar con Claude.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 800)
    }
}

extension SettingsView {
    func move(_ t: IslandModel.Tab, _ d: Int) {
        guard let i = order.firstIndex(of: t), order.indices.contains(i + d) else { return }
        order.swapAt(i, i + d); TabPrefs.setOrder(order)
    }
}

enum LoginItem {
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSLog("Isla: login item: \(error)") }
    }
}
