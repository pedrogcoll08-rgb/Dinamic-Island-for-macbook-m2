#!/usr/bin/env python3
"""Conecta (o desconecta) Claude Code con la isla: añade/quita hooks en ~/.claude/settings.json SIN tocar los que ya hay.
  python3 instalar_hooks_claude.py instalar   |   desinstalar   |   estado
Antes de instalar guarda una copia: ~/.claude/settings.json.isla_copia"""
import json, os, shutil, sys
S = os.path.expanduser("~/.claude/settings.json")
SCRIPT = os.path.expanduser("~/.claude/hooks/isla_claude_evento.sh")
ORIGEN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "isla_claude_evento.sh")
EVENTOS = ["UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SubagentStop", "SessionEnd"]

def cargar(): return json.load(open(S, encoding="utf-8"))
def es_nuestro(h): return SCRIPT in (h.get("command") or "")

def estado():
    d = cargar(); n = 0
    for ev in EVENTOS:
        for g in d.get("hooks", {}).get(ev, []):
            n += sum(1 for h in g.get("hooks", []) if es_nuestro(h))
    return n

def instalar():
    os.makedirs(os.path.dirname(SCRIPT), exist_ok=True)
    shutil.copy2(ORIGEN, SCRIPT); os.chmod(SCRIPT, 0o755)
    if not os.path.exists(S + ".isla_copia"): shutil.copy2(S, S + ".isla_copia")
    d = cargar(); hooks = d.setdefault("hooks", {})
    for ev in EVENTOS:
        grupos = hooks.setdefault(ev, [])
        if any(es_nuestro(h) for g in grupos for h in g.get("hooks", [])): continue
        grupos.append({"hooks": [{"type": "command", "command": SCRIPT, "timeout": 5}]})
    json.dump(d, open(S, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("instalados:", estado(), "hooks de Isla")

def desinstalar():
    d = cargar()
    for ev in list(d.get("hooks", {})):
        nuevos = []
        for g in d["hooks"][ev]:
            g["hooks"] = [h for h in g.get("hooks", []) if not es_nuestro(h)]
            if g["hooks"]: nuevos.append(g)
        if nuevos: d["hooks"][ev] = nuevos
        else: del d["hooks"][ev]
    json.dump(d, open(S, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("quedan:", estado())

a = sys.argv[1] if len(sys.argv) > 1 else "estado"
{"instalar": instalar, "desinstalar": desinstalar, "estado": lambda: print("hooks de Isla instalados:", estado())}[a]()
