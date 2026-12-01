# Dinamic Island for MacBook (M2 y cualquier Mac con notch)

**Isla** convierte el notch de tu MacBook en una *Dynamic Island* nativa: se despliega al pasar el cursor, no roba el foco, **arranca sola al iniciar sesión y siempre está abierta** (si se cierra o falla, macOS la vuelve a abrir en ~2 s mediante un LaunchAgent; se desactiva en Ajustes › «Abrir al iniciar el Mac y mantener Isla siempre abierta»).
Está hecha en Swift/SwiftUI/AppKit, usa el **Liquid Glass** de macOS 26 y no necesita cuentas ni claves.

> **¿Quieres instalarla con Claude Code?** Abre este repositorio con Claude Code y dile: *«Instala esta app»*. Seguirá `CLAUDE.md` paso a paso.
> **¿A mano?** `./install.sh` (necesitas macOS 26+, Command Line Tools de Apple con Swift 6, y un Mac con notch).

*English: a native Dynamic Island for the MacBook notch (macOS 26+, notch Macs). Clone, run `./install.sh`, hover the notch. See `CLAUDE.md` if you want Claude Code to install it for you.*

## Qué hace
- 🎵 **Música y vídeo** de cualquier app (Música, Spotify, Safari, Chrome, YouTube…): carátula y **ecualizador en tiempo real** (FFT del audio del sistema) en el notch, controles, barra para saltar, aviso grande al cambiar de canción y fondo **«Reflejo»** con la portada.
- 🪟 **Cuatro aspectos**: Sólido, Cristal, Transparente y Reflejo (Liquid Glass). Botón ◐ en la isla.
- 🗂️ **Estanterías flotantes (como Dropover)**: agita el ratón arrastrando un archivo y sale una estantería junto al cursor. Guarda *referencias* (no mueve nada hasta que lo arrastras fuera), varias a la vez, acciones instantáneas (AirDrop, Mail, Mensajes, soltar sobre una carpeta para moverla al instante), «Mover a…», portapapeles, capturas, Quick Look, cambiar nombre.
- 🤖 **Claude por voz o escribiendo** (⌃⌥C): usa tu `claude` (Claude Code CLI) con tu suscripción. Solo lee archivos y busca en la web, salvo que actives «Dejar que Claude actúe».
- `</>` **Claude Code en el notch**: cronómetro mientras trabaja, aviso al pedir permiso o terminar, lista de sesiones.
- 📞 **AirDrop y llamadas del iPhone**: aceptar/rechazar/contestar desde la isla (vía Accesibilidad: macOS no ofrece otra forma).
- Temporizador, calendario, búsqueda tipo Spotlight (⌃⌥Espacio), batería/cargador, auriculares Bluetooth con batería, modo Concentración, volumen y brillo, animación al desbloquear.
- 🎓 **Clases** *(opcional)*: exámenes y tareas desde tu propio servidor (ver abajo).
- ⚙️ **Ajustes › Funciones de la barra**: añade, quita y reordena las funciones.

## Requisitos
- macOS **26 (Tahoe)** o superior · Mac con **notch** (MacBook Air/Pro 2021 en adelante) · Apple Silicon recomendado
- Command Line Tools con **Swift 6** (`xcode-select --install`)
- Opcional: [Claude Code](https://claude.com/claude-code) (`claude` en el PATH) para el modo voz/escritura

## Instalar / desinstalar
```bash
git clone <este-repositorio> && cd <carpeta>
./install.sh          # compila, instala en /Applications y la abre
./uninstall.sh        # la quita y borra sus datos
```
Opcional, para que macOS no vuelva a pedirte los permisos al recompilar: `scripts/crear_certificado.sh` (certificado local, no se sube a ningún sitio).

## Permisos (todos opcionales; macOS los pide al usar cada función)
Calendarios · Bluetooth · Concentración · Micrófono y Reconocimiento de voz · **Accesibilidad** (AirDrop/llamadas desde la isla y ocultar el indicador gris de volumen).

## Atajos
| Atajo | Acción |
|---|---|
| ⌃⌥Espacio | Búsqueda en la isla |
| ⌃⌥C | Hablar con Claude |
| ⌥⇧Espacio / ⌥⇧A / ⌥⇧R / ⌥⇧S / ⌥⇧D | Estantería nueva / del portapapeles / reabrir la última / siguiente / ocultar-mostrar todas |
| Agitar el ratón (o Mayúsculas) arrastrando un archivo | Abre una estantería junto al cursor |

## Privacidad
Sin telemetría. Nada sale de tu Mac salvo: (1) el modo voz/escritura, que ejecuta **tu** `claude` local (lo que dictas va a Anthropic como en cualquier uso de Claude Code); (2) «Clases», solo si la configuras, y solo hacia **tu** servidor. La captura de audio del sistema (ecualizador) solo mide niveles: no graba ni guarda audio.

## Clases (opcional)
Crea `~/.config/isla/clases.json`:
```json
{ "url": "https://tu-servidor/api/tareas", "key": "tu-clave" }
```
`key` se envía en la cabecera `X-Aula-Key`. La API debe devolver `{"examenes":[{"id","nombre","fecha":"AAAA-MM-DD"}], "tareas":[{"uid","titulo","curso","fin":"ISO8601","hecha":false}], "sesiones":{"moodle":true,"classroom":true}}`. Sin ese fichero la pestaña no aparece y no se hace ninguna petición.

## Claude Code en el notch (opcional)
Ajustes › Claude Code › **Conectar** añade unos avisos (*hooks*) a `~/.claude/settings.json` sin tocar los tuyos (copia en `settings.json.isla_copia`). Los escribe `scripts/isla_claude_evento.sh` en `~/Library/Application Support/Isla/claude-events/`. «Desconectar» los quita.

## Cómo está hecho
- **Ventana del notch** (`IslandController`): `NSPanel` transparente sin foco, por encima de la barra de menús, en todos los Spaces. Medidas reales del notch con `NSScreen`; el ratón se sigue con monitores globales (sin permisos).
- **Forma y animación** (`NotchShape`, `IslandViews`): silueta con aletas cóncavas, fases (inactiva, compacta, aviso, expandida, soltar) con muelles.
- **Reproduciendo ahora**: desde macOS 15.4 MediaRemote solo da datos a procesos de Apple. `Adapter/isla_mr.m` se carga **dentro de `/usr/bin/perl`** y emite JSON por stdout. Si una actualización de macOS lo rompe, solo falla la música.
- **Ecualizador real** (`AudioLevelService`): captura de audio del sistema de CoreAudio + FFT (Accelerate) en 4 bandas; animación con Core Animation (casi sin CPU).
- **Estanterías** (`ShelfService`, `ShelfPanel`): referencias a archivos, detección de «agitar», acciones instantáneas.
- **Cristal** (`IslandViews`): desenfoque + tinte uniforme + `glassEffect`; solo existe mientras la isla está desplegada.
- **AirDrop/llamadas** (`NotificationBridge`): lee los avisos del Centro de notificaciones por Accesibilidad y pulsa el botón por ti.
- Rendimiento típico: ~0,5 % de CPU con música en el notch, ~50 MB.

## Compilar y depurar
```bash
scripts/build.sh                                   # genera build/Isla.app
defaults write com.isladinamica.app debug -bool true   # activa órdenes de depuración
swiftc -O scripts/isla_debug.swift -o build/isla_debug
build/isla_debug expand:music    # también: collapse, volume:0.6, charging, track, shelf, codetest:Stop …
swiftc -O scripts/fake_player.swift -o build/fake_player && build/fake_player   # «Reproduciendo ahora» de prueba
```
Quita la marca al terminar: `defaults delete com.isladinamica.app debug`.

## Límites
Sin Siri AI ni SDK de Live Activities de terceros (llega con macOS 27.3); el táctil no existe en el M2. Aceptar AirDrop y contestar llamadas dependen de que macOS muestre el aviso. No replica de Dropover: acoplar al borde, carpetas vigiladas ni nube.

## Licencia
MIT.
