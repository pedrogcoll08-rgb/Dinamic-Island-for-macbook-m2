import SwiftUI
import ServiceManagement

/// Ajustes con el aspecto de Ajustes del Sistema: cajas plegables con icono de color y un resumen a la derecha.
/// Las explicaciones largas van en el botón ⓘ de cada opción, no en la lista.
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
    @AppStorage("btMusicMode") private var btMusicMode = true
    /// cajas abiertas (se recuerdan entre aperturas)
    @AppStorage("settingsOpen") private var openRaw = "general"
    var onChange: () -> Void = {}

    var body: some View {
        Form {
            box("general", "General", "gearshape.fill", .gray) {
                Toggle("Abrir al pasar el cursor por el notch", isOn: $hoverOpen)
                if hoverOpen {
                    LabeledContent("Retardo") {
                        HStack {
                            Slider(value: $hoverDelay, in: 0.05...0.6).frame(width: 160)
                            Text("\(Int(hoverDelay * 1000)) ms").monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                Toggle("Vibración en el trackpad", isOn: $haptics)
                Toggle(isOn: $keepAlive) {
                    Info("Mantener Isla siempre abierta", "Se abre al iniciar el Mac y, si se cierra o falla, macOS la vuelve a abrir. Para cerrarla del todo, apaga esto y ciérrala.")
                }.onChange(of: keepAlive) { _, v in if v { KeepAlive.enable() } else { KeepAlive.disable() } }
                Toggle("Icono en la barra de menús", isOn: $showStatusIcon).onChange(of: showStatusIcon) { _, _ in onChange() }
            } summary: { EmptyView() }

            box("look", "Aspecto", "paintbrush.fill", .purple) {
                Picker(selection: $style) {
                    Text("Sólido").tag("solid"); Text("Cristal").tag("glass"); Text("Transparente").tag("clear"); Text("Reflejo").tag("tinted")
                } label: {
                    Info("Estilo", "Sólido es negro como el notch. Cristal, Transparente y Reflejo usan el Liquid Glass de macOS 26 al desplegarse. Reflejo tiñe la isla con la portada y la funde con la siguiente al cambiar de canción.")
                }.pickerStyle(.segmented)
            } summary: { Text(styleName) }

            box("bar", "Barra de la isla", "rectangle.3.group.fill", .blue) {
                ForEach(order) { t in
                    HStack(spacing: 8) {
                        Image(systemName: t.icon).frame(width: 20).foregroundStyle(.secondary)
                        Text(t.label)
                        Spacer()
                        Button { move(t, -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless).disabled(order.first == t).help("Subir")
                        Button { move(t, 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless).disabled(order.last == t).help("Bajar")
                        Toggle("", isOn: Binding(get: { _ = tick; return TabPrefs.isOn(t) }, set: { TabPrefs.set(t, $0); tick += 1 }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
                Hint("Quitar una función también apaga sus avisos y su atajo.")
            } summary: { Text("\(visibleTabs) de \(order.count)") }

            box("activities", "Avisos en la isla", "bell.badge.fill", .red) {
                Toggle("Música y vídeo", isOn: $nowPlaying)
                if nowPlaying { Toggle("Mostrar la canción al cambiar", isOn: $peekOnTrack).padding(.leading, 16) }
                Toggle("Cargador y batería baja", isOn: $battery)
                Toggle("Auriculares y accesorios Bluetooth", isOn: $bluetooth)
                Toggle("Modo Concentración", isOn: $focus)
                Toggle("Animación al desbloquear el Mac", isOn: $unlock)
                Toggle("Bandeja de archivos y AirDrop", isOn: $shelf)
            } summary: { Text("\(activeCount) de 6") }

            box("sound", "Sonido, volumen y brillo", "speaker.wave.2.fill", .pink) {
                Toggle("Mostrar volumen y brillo en la isla", isOn: $hud)
                if hud {
                    Toggle(isOn: $replaceHUD) {
                        Info("Ocultar el indicador gris de macOS", "Necesita el permiso de Accesibilidad. Sin él, la isla muestra el volumen y el brillo junto al indicador de macOS.")
                    }.padding(.leading, 16).onChange(of: replaceHUD) { _, v in
                        if v && !SystemHUDService.trusted { SystemHUDService.requestTrust() }
                        onChange()
                    }
                }
                Toggle(isOn: $btMusicMode) {
                    Info("Usar siempre el micrófono del Mac", "Al conectar unos auriculares Bluetooth, macOS usa su micrófono y los pone en modo llamada (la música suena hueca). Con esto Isla vuelve al micrófono del Mac. Si eliges a mano el de los auriculares en Ajustes del Sistema, se respeta hasta que los desconectes. Nunca cambia la salida.")
                }.onChange(of: btMusicMode) { _, v in if v { AudioLevelService.shared.keepBluetoothInMusicMode() } }
            } summary: { EmptyView() }

            box("shelves", "Estanterías", "tray.2.fill", .teal) {
                Toggle("Abrir al agitar el ratón arrastrando un archivo", isOn: $shelfShake)
                Toggle("Abrir al arrastrar con Mayúsculas", isOn: $shelfShift)
                Toggle("Estantería nueva con cada captura", isOn: $shelfScreens).onChange(of: shelfScreens) { _, _ in onChange() }
                Hint("Soltar en una estantería no mueve nada: guarda una referencia.")
            } summary: { EmptyView() }

            box("bridge", "AirDrop y llamadas", "dot.radiowaves.left.and.right", .green) {
                Toggle(isOn: $bridge) {
                    Info("Aceptar AirDrop y contestar llamadas desde la isla", "macOS no deja a una app hacerlo por su cuenta: Isla lee el aviso del sistema y pulsa el botón por ti. Para eso necesita el permiso de Accesibilidad.")
                }
                permissionRow(NotificationBridge.trusted, ok: "Accesibilidad concedida", missing: "Falta el permiso de Accesibilidad") { NotificationBridge.requestTrust() }
            } summary: { Status(on: NotificationBridge.trusted) }

            box("voice", "Claude por voz", "waveform", .orange) {
                Picker("Modelo", selection: $claudeModel) {
                    Text("Sonnet").tag("sonnet"); Text("Opus").tag("opus"); Text("Haiku").tag("haiku"); Text("El de Claude Code").tag("auto")
                }
                Toggle("Leer las respuestas en voz alta", isOn: $claudeSpeak)
                Toggle(isOn: $claudeActions) {
                    Info("Permitir que actúe en el Mac", "Apagado, Claude solo lee archivos y busca en la web. Encendido puede editar archivos y ejecutar comandos sin preguntar.")
                }
            } summary: { Text(modelName) }

            box("code", "Claude Code en el notch", "terminal.fill", Color(red: 0.85, green: 0.47, blue: 0.34)) {
                Toggle("Mostrar cuando trabaja, termina o pide permiso", isOn: $codeLive)
                LabeledContent("Avisar al terminar si tardó más de") {
                    Stepper("\(Int(codeMinSecs)) s", value: $codeMinSecs, in: 0...300, step: 5).monospacedDigit()
                }
                HStack {
                    Info(hooksOk ? "Conectado" : "Sin conectar", "Conectar añade unos avisos a ~/.claude/settings.json sin tocar los tuyos (copia en settings.json.isla_copia). Valen para VS Code y Terminal; las sesiones abiertas no los ven hasta reiniciarlas.")
                    Spacer()
                    Button(hooksOk ? "Desconectar" : "Conectar") { CodeHooks.run(hooksOk ? "desinstalar" : "instalar"); hooksOk = CodeHooks.installed }
                }
            } summary: { Status(on: hooksOk) }

            box("keys", "Atajos de teclado", "keyboard.fill", .indigo) {
                Group {
                    key("Búsqueda en la isla", "⌃⌥Espacio")
                    key("Hablar con Claude", "⌃⌥C")
                    key("Estantería nueva", "⌥⇧Espacio")
                    key("Estantería del portapapeles", "⌥⇧A")
                    key("Reabrir la última estantería", "⌥⇧R")
                    key("Siguiente estantería", "⌥⇧S")
                    key("Ocultar / mostrar estanterías", "⌥⇧D")
                }
                DisclosureGroup("Dentro de una estantería") {
                    key("Vista rápida", "Espacio"); key("Quitar", "⌫"); key("Copiar / pegar", "⌘C  ⌘V")
                    key("Cerrar", "⌘W"); key("Cerrar todas", "⌃⌥W")
                }
            } summary: { EmptyView() }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 420, idealHeight: 620)
    }

    // MARK: piezas

    /// Una caja plegable al estilo de Ajustes del Sistema.
    @ViewBuilder
    private func box<C: View, S: View>(_ id: String, _ title: String, _ icon: String, _ color: Color,
                                        @ViewBuilder content: @escaping () -> C, @ViewBuilder summary: () -> S) -> some View {
        Section {
            DisclosureGroup(isExpanded: expanded(id)) {
                content()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
                    Text(title).font(.body.weight(.medium))
                    Spacer()
                    summary().foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.snappy) { expanded(id).wrappedValue.toggle() } }
            }
        }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(get: { openRaw.split(separator: ",").contains(Substring(id)) },
                set: { on in
                    var s = Set(openRaw.split(separator: ",").map(String.init))
                    if on { s.insert(id) } else { s.remove(id) }
                    openRaw = s.sorted().joined(separator: ",")
                })
    }

    private func key(_ what: String, _ keys: String) -> some View {
        LabeledContent(what) { Text(keys).font(.system(.body, design: .rounded)).foregroundStyle(.secondary) }
    }

    @ViewBuilder
    private func permissionRow(_ ok: Bool, ok okText: String, missing: String, ask: @escaping () -> Void) -> some View {
        HStack {
            Label(ok ? okText : missing, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Spacer()
            if !ok { Button("Conceder…", action: ask) }
        }
    }

    private var visibleTabs: Int { _ = tick; return order.filter { TabPrefs.isOn($0) }.count }
    private var activeCount: Int { [nowPlaying, battery, bluetooth, focus, unlock, shelf].filter { $0 }.count }
    private var styleName: String { ["solid": "Sólido", "glass": "Cristal", "clear": "Transparente", "tinted": "Reflejo"][style] ?? "" }
    private var modelName: String { ["sonnet": "Sonnet", "opus": "Opus", "haiku": "Haiku", "auto": "Claude Code"][claudeModel] ?? "" }
}

/// Texto con un botón ⓘ que abre la explicación en un globo (como en Ajustes del Sistema).
private struct Info: View {
    let title: String, help: String
    @State private var show = false
    init(_ title: String, _ help: String) { self.title = title; self.help = help }
    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Button { show.toggle() } label: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                .buttonStyle(.borderless)
                .popover(isPresented: $show, arrowEdge: .trailing) {
                    Text(help).font(.callout).fixedSize(horizontal: false, vertical: true).frame(width: 260).padding(12)
                }
        }
    }
}

private struct Hint: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.footnote).foregroundStyle(.secondary) }
}

private struct Status: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(on ? .green : .orange)
    }
}

extension SettingsView {
    func move(_ t: IslandModel.Tab, _ d: Int) {
        guard let i = order.firstIndex(of: t), order.indices.contains(i + d) else { return }
        withAnimation(.snappy) { order.swapAt(i, i + d) }
        TabPrefs.setOrder(order)
    }
}

enum LoginItem {
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSLog("Isla: login item: \(error)") }
    }
}
