#!/bin/bash
# Instala Isla (Dynamic Island para el notch del MacBook) compilándola desde el código fuente.
#   ./install.sh                    compila, instala en /Applications y la abre
#   INSTALL_DIR=~/Applications ./install.sh --no-launch
set -euo pipefail
cd "$(dirname "$0")"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
LAUNCH=1; [ "${1:-}" = "--no-launch" ] && LAUNCH=0

say() { printf '\033[1m▸ %s\033[0m\n' "$*"; }
fail() { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

say "Comprobando requisitos"
[ "$(uname -s)" = "Darwin" ] || fail "Isla es solo para macOS."
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
[ "$MAJOR" -ge 26 ] || fail "Hace falta macOS 26 (Tahoe) o superior: usa el Liquid Glass del sistema. Tienes $(sw_vers -productVersion)."
if ! command -v swift >/dev/null 2>&1 || ! command -v clang >/dev/null 2>&1; then
  fail "Faltan las herramientas de desarrollo de Apple. Instálalas con:  xcode-select --install   y vuelve a ejecutar ./install.sh"
fi
SWIFT_MAJOR=$(swift --version 2>&1 | grep -oE 'Swift version [0-9]+' | grep -oE '[0-9]+$' | head -1)
[ "${SWIFT_MAJOR:-0}" -ge 6 ] || fail "Hace falta Swift 6 o superior (tienes $(swift --version 2>&1 | head -1)). Actualiza las Command Line Tools: softwareupdate --list"
swift --version 2>&1 | head -1
# la isla solo se dibuja en una pantalla con notch
if ! system_profiler SPDisplaysDataType 2>/dev/null | grep -qiE "built-in|integrada"; then echo "  (aviso) No veo pantalla integrada."; fi
echo "  Nota: Isla se muestra en el notch; en un Mac sin notch no se verá nada."

say "Compilando (1-3 minutos la primera vez)"
scripts/build.sh

say "Instalando en $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
pkill -x IslaDinamica 2>/dev/null || true
sleep 0.5
rm -rf "$INSTALL_DIR/Isla.app"
cp -R build/Isla.app "$INSTALL_DIR/Isla.app"
xattr -cr "$INSTALL_DIR/Isla.app" 2>/dev/null || true
# el LaunchAgent «siempre abierta» puede haberla relanzado con la versión vieja mientras se copiaba: se cierra otra vez
pkill -x IslaDinamica 2>/dev/null || true
sleep 0.5

if [ "$LAUNCH" = "1" ]; then
  say "Abriendo Isla"
  open "$INSTALL_DIR/Isla.app"
  sleep 2
  pgrep -x IslaDinamica >/dev/null && echo "  Isla está en marcha." || echo "  (no se ve el proceso: ábrela a mano desde $INSTALL_DIR)"
fi

cat <<'MSG'

✓ Listo. Pasa el cursor por el notch.

Permisos que macOS irá pidiendo la primera vez que uses cada función (todos opcionales):
  · Calendarios · Bluetooth · Concentración · Micrófono y Reconocimiento de voz (modo voz)
  · Accesibilidad (aceptar AirDrop / contestar llamadas desde la isla, y ocultar el indicador gris de volumen)
Ajustes de la app: icono de cápsula en la barra de menús › Ajustes…  (o el engranaje dentro de la isla)
MSG
