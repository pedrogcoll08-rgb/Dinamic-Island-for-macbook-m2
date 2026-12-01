# Instrucciones para Claude Code — instalar «Isla» (Dynamic Island para el notch del MacBook)

Si el usuario te pide **instalar esta app** (o «pásale este repo a Claude Code»), haz exactamente esto. No necesitas ninguna clave, cuenta ni dato personal.

## 1. Comprueba el Mac
Ejecuta y lee la salida:
```bash
sw_vers -productVersion      # debe ser 26.0 o superior (macOS Tahoe: usa el Liquid Glass del sistema)
uname -m                     # arm64 (Apple Silicon) recomendado
swift --version              # debe ser Swift 6 o superior
system_profiler SPDisplaysDataType | head -30
```
- **Sin notch** (Mac sin muesca en la pantalla): avisa al usuario de que Isla solo se dibuja en el notch; no se verá nada. Pregunta si quiere seguir.
- **Sin Swift/clang** (`command not found`): pide al usuario que ejecute `xcode-select --install` (abre una ventana de Apple; no se puede automatizar) y espera a que termine.
- **macOS < 26**: dile que no es compatible y para ahí.

## 2. Instala
Desde la carpeta del repositorio:
```bash
./install.sh
```
Compila desde el código (1-3 min la primera vez), instala `Isla.app` en `/Applications` y la abre. Si `/Applications` no es escribible: `INSTALL_DIR="$HOME/Applications" ./install.sh`.

Si falla la compilación, **lee el error y arréglalo** (suelen ser Command Line Tools antiguas: `softwareupdate --list`) y vuelve a ejecutar. No cambies de lenguaje ni de enfoque.

## 3. (Opcional) Que los permisos no se pierdan al recompilar
```bash
scripts/crear_certificado.sh   # crea un certificado de firma LOCAL en el llavero del usuario
./install.sh                   # vuelve a firmar con él
```
Sin esto la app se firma «ad-hoc» y macOS vuelve a pedir los permisos tras cada recompilación. Solo hace falta si el usuario va a modificar y recompilar la app.

## 4. Dile al usuario qué verá
- Pasa el cursor por el notch: se despliega la isla. Icono de cápsula en la barra de menús › **Ajustes…** para activar o quitar funciones.
- macOS pedirá permisos la **primera vez** que use cada función (todos opcionales): Calendarios, Bluetooth, Concentración, Micrófono y Reconocimiento de voz (modo voz), **Accesibilidad** (aceptar AirDrop / contestar llamadas desde la isla).
- Atajos: **⌃⌥Espacio** búsqueda · **⌃⌥C** hablar con Claude · **⌥⇧Espacio** estantería flotante nueva (agitar el ratón arrastrando un archivo también la abre).
- «Claude Code en el notch»: Ajustes › Claude Code › **Conectar** (añade avisos a `~/.claude/settings.json`; antes hace copia en `settings.json.isla_copia`).
- «Clases» es opcional y requiere un servidor propio: ver el README. Sin configurar no hace nada.
- Si el usuario ya tiene **Dropover** abierto, comparte atajos y el arrastre al notch con Isla: recomiéndale cerrar uno de los dos.

- Isla se mantiene siempre abierta: la primera vez que arranca instala un LaunchAgent (`~/Library/LaunchAgents/<id>.keepalive.plist`) que la abre al iniciar sesión y la relanza si se cierra. Se apaga en Ajustes o con `./uninstall.sh`.

## 5. Desinstalar
```bash
./uninstall.sh
```

## Notas para quien modifique el código
- Estructura y arquitectura: `README.md`. Compilar sin instalar: `scripts/build.sh` (genera `build/Isla.app`).
- La lectura de «Reproduciendo ahora» usa un puente (`Adapter/isla_mr.m`) que se carga dentro de `/usr/bin/perl`; se compila en `scripts/build.sh`.
- Pruebas manuales: `defaults write com.isladinamica.app debug -bool true` activa órdenes de depuración (`scripts/isla_debug.swift`); quitar la marca al terminar.
- No subas nunca claves, tokens ni rutas personales. `.gitignore` excluye `build/`, `.build/` y `*.dylib`.
