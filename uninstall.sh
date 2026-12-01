#!/bin/bash
# Desinstala Isla y sus restos. No toca nada más.
set -u
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
pkill -x IslaDinamica 2>/dev/null || true
pkill -f libisla_mr.dylib 2>/dev/null || true
rm -rf "$INSTALL_DIR/Isla.app"
rm -rf "$HOME/Library/Application Support/Isla"
# quita los avisos que Isla pudo añadir a Claude Code (si los conectaste desde Ajustes)
if [ -f scripts/instalar_hooks_claude.py ] && [ -f "$HOME/.claude/settings.json" ]; then python3 scripts/instalar_hooks_claude.py desinstalar || true; fi
rm -f "$HOME/.claude/hooks/isla_claude_evento.sh"
for id in com.isladinamica.app; do defaults delete "$id" 2>/dev/null || true; done
echo "Isla desinstalada. (Los permisos de macOS se pueden quitar en Ajustes del Sistema › Privacidad y seguridad.)"
# quita el servicio que mantenía Isla abierta
launchctl bootout "gui/$(id -u)/com.isladinamica.app.keepalive" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.isladinamica.app.keepalive.plist"
