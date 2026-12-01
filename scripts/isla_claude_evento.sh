#!/bin/bash
# Hook de Claude Code → Isla. Escribe el último evento de cada sesión en
#   ~/Library/Application Support/Isla/claude-events/<session>.json
# y Isla (que vigila esa carpeta) lo muestra en el notch. Es rápido, no escribe nada en stdout y SIEMPRE sale con 0 (nunca puede romper Claude Code).
D="$HOME/Library/Application Support/Isla/claude-events"
mkdir -p "$D" 2>/dev/null
IN=$(cat)
S=$(printf '%s' "$IN" | /usr/bin/jq -r '.session_id // empty' 2>/dev/null)
[ -z "$S" ] && exit 0
EV=$(printf '%s' "$IN" | /usr/bin/jq -r '.hook_event_name // empty' 2>/dev/null)
if [ "$EV" = "SessionEnd" ]; then rm -f "$D/$S.json"; exit 0; fi
printf '%s' "$IN" | /usr/bin/jq -c --arg ts "$(date +%s)" '{s:.session_id, ev:.hook_event_name, cwd:(.cwd // ""), tool:(.tool_name // ""), msg:(.message // ""), ts:($ts|tonumber)}' > "$D/$S.json.tmp" 2>/dev/null && mv -f "$D/$S.json.tmp" "$D/$S.json"
exit 0
