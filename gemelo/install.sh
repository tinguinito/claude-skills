#!/usr/bin/env bash
# install.sh: instala la maquinaria del gemelo digital en el entorno de Claude Code (~/.claude).
#
# Qué hace (idempotente):
#   1. Enlaza por SYMLINK (no copia) los comandos, el agente y los hooks del kit, así editar el kit
#      actualiza todas las sesiones. Lo que ya exista en esas rutas y no sea el enlace correcto se
#      mueve antes a una carpeta de respaldos fuera de los directorios de comandos y skills:
#      ~/.claude/respaldos/gemelo-kit/<fecha-hora>/
#   2. Siembra un corpus VACÍO solo si aún no tienes uno (no pisa tu perfil).
#   3. Guarda tu handle en <corpus>/USER.
#   4. Engancha los hooks en settings.json sin duplicar: si un hook del kit ya está enganchado
#      desde otra ruta, no agrega otro y lo informa. Respalda settings.json antes de editarlo.
#
# Uso:
#   ./install.sh [opciones] [handle]
#     --dry-run         muestra lo que haría, sin tocar nada
#     --guardia-pkill   además enlaza y engancha hooks/hook-deny-pkill-patron.sh (PreToolUse, Bash;
#                       requiere jq). Sin esta opción ese hook no se toca.
#     -h, --help        esta ayuda
#   handle = tu identificador para las bitácoras (p. ej. "ana"); si se omite, lo pregunta.
#
# Variables opcionales:
#   CLAUDE_HOME             entorno de Claude Code (por defecto ~/.claude)
#   ESTILO_DECISIONES_DIR   carpeta del corpus (por defecto $CLAUDE_HOME/estilo-decisiones);
#                           si la defines, se escribe también en el bloque "env" de settings.json
#                           para que los hooks y comandos la vean.
set -euo pipefail

DRY=0
PKILL=0
HANDLE_ARG=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --guardia-pkill) PKILL=1 ;;
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Opción desconocida: $a" >&2; exit 2 ;;
    *) HANDLE_ARG="$a" ;;
  esac
done

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_HOME="${CLAUDE_HOME:-$HOME/.claude}"
ED_DEFAULT="$CLAUDE_HOME/estilo-decisiones"
ED="${ESTILO_DECISIONES_DIR:-$ED_DEFAULT}"
TS="$(date +%Y%m%d-%H%M%S)"
RESPALDO="$CLAUDE_HOME/respaldos/gemelo-kit/$TS"

run() {
  if [ "$DRY" -eq 1 ]; then
    printf '  [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

respaldar() {  # respaldar <ruta> <subcarpeta>
  local src="$1" sub="$2"
  run mkdir -p "$RESPALDO/$sub"
  run mv "$src" "$RESPALDO/$sub/"
  echo "  · respaldado $src -> $RESPALDO/$sub/"
}

enlazar() {  # enlazar <origen en el kit> <directorio destino> <subcarpeta de respaldo>
  local src="$1" dir="$2" sub="$3"
  local dst="$dir/$(basename "$src")"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    echo "  · $dst ya enlazado"
    return
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    respaldar "$dst" "$sub"
  fi
  run ln -s "$src" "$dst"
  echo "  ✓ $dst -> $src"
}

echo "== Instalando el gemelo (claude-skills/gemelo) en: $CLAUDE_HOME =="
[ "$DRY" -eq 1 ] && echo "   (modo --dry-run: no se modifica nada)"
echo "   Corpus: $ED"

# 1) Maquinaria por enlace simbólico.
run mkdir -p "$CLAUDE_HOME/commands" "$CLAUDE_HOME/agents" "$CLAUDE_HOME/hooks" "$ED"
for f in "$KIT_DIR"/commands/*.md; do enlazar "$f" "$CLAUDE_HOME/commands" commands; done
for f in "$KIT_DIR"/agents/*.md;   do enlazar "$f" "$CLAUDE_HOME/agents"   agents;   done
for f in "$KIT_DIR"/hooks/*.sh; do
  # La guardia de pkill es opcional: sin --guardia-pkill no se enlaza, para no reemplazar un archivo
  # de igual nombre que otra configuración ya tenga enganchado.
  if [ "$(basename "$f")" = "hook-deny-pkill-patron.sh" ] && [ "$PKILL" -eq 0 ]; then
    continue
  fi
  enlazar "$f" "$CLAUDE_HOME/hooks" hooks
done
run chmod +x "$KIT_DIR"/hooks/*.sh

# La guardia de pkill lee el comando con jq; sin jq queda en fail-open y no protege nada.
if [ "$PKILL" -eq 1 ] && ! command -v jq >/dev/null 2>&1; then
  echo "  ! --guardia-pkill: no se encontró jq. El hook queda enganchado pero deja pasar todo hasta que" >&2
  echo "    instales jq (p. ej. brew install jq, o apt install jq)." >&2
fi

# 2) Corpus semilla: SOLO si no existe (no pisar un perfil ya construido).
for f in GLOBAL.md GLOBAL-DIGEST.md INDEX.md PENDING.md; do
  if [ ! -f "$ED/$f" ]; then
    run cp "$KIT_DIR/templates/$f" "$ED/$f"
    echo "  ✓ sembrado $f (vacío)"
  else
    echo "  · $f ya existe, se conserva"
  fi
done

# 3) Handle de usuario (por persona).
if [ ! -f "$ED/USER" ]; then
  handle="$HANDLE_ARG"
  if [ -z "$handle" ] && [ "$DRY" -eq 0 ]; then
    printf "  Tu identificador (handle) para las bitácoras [ej: ana]: "
    read -r handle </dev/tty || true
  fi
  handle="${handle:-$(git config user.name 2>/dev/null | tr '[:upper:] ' '[:lower:]-' | tr -cd 'a-z0-9-')}"
  handle="${handle:-usuario}"
  if [ "$DRY" -eq 1 ]; then
    echo "  [dry-run] escribiría USER = $handle"
  else
    printf '%s\n' "$handle" > "$ED/USER"
    echo "  ✓ USER = $handle"
  fi
else
  echo "  · USER ya definido ($(cat "$ED/USER"))"
fi

# 4) Enganchar los hooks en settings.json.
SETTINGS="$CLAUDE_HOME/settings.json"
python3 - "$SETTINGS" "$CLAUDE_HOME" "$HOME" "$DRY" "$PKILL" "$ED" "$ED_DEFAULT" "$RESPALDO" <<'PY'
import json, os, shutil, sys
path, claude_home, home, dry, pkill, ed, ed_default, respaldo = sys.argv[1:9]
dry, pkill = dry == "1", pkill == "1"

# Rutas con $HOME literal cuando se puede, para que settings.json sirva en otra máquina.
base = claude_home
if base == home or base.startswith(home + "/"):
    base = "$HOME" + base[len(home):]
hooks_dir = base + "/hooks"

data = {}
if os.path.exists(path):
    with open(path) as f:
        try:
            data = json.load(f)
        except Exception:
            print("  ! settings.json no es JSON válido: no se toca. Engancha los hooks a mano (ver README).")
            sys.exit(0)

wanted = [
    ("SessionStart",     None,   "estilo-sessionstart.sh"),
    ("SessionEnd",       None,   "estilo-sessionend.sh"),
    ("PreCompact",       None,   "estilo-precompact.sh"),
    ("UserPromptSubmit", None,   "estilo-guardia-contexto.sh"),
]
if pkill:
    wanted.append(("PreToolUse", "Bash", "hook-deny-pkill-patron.sh"))

hooks = data.setdefault("hooks", {})
changed = False
for event, matcher, script in wanted:
    groups = hooks.setdefault(event, [])
    existing = [h.get("command", "") for g in groups for h in g.get("hooks", [])
                if script in h.get("command", "")]
    cmd = 'bash "%s/%s"' % (hooks_dir, script)
    if existing:
        mismas = (hooks_dir + "/" + script, claude_home + "/hooks/" + script)
        if any(m in c for c in existing for m in mismas):
            print("  · %s ya enganchado (%s)" % (script, event))
        else:
            print("  · %s ya enganchado desde otra ruta (%s): %s" % (script, event, existing[0]))
            print("    no se agrega otro para no duplicarlo; si quieres usar el del kit, cambia esa ruta a %s/%s" % (hooks_dir, script))
        continue
    group = {"hooks": [{"type": "command", "command": cmd}]}
    if matcher:
        group = {"matcher": matcher, **group}
    groups.append(group)
    changed = True
    print("  %s %s en %s" % ("[dry-run] engancharía" if dry else "✓ enganchado", script, event))

if ed != ed_default:
    env = data.setdefault("env", {})
    if env.get("ESTILO_DECISIONES_DIR") != ed:
        env["ESTILO_DECISIONES_DIR"] = ed
        changed = True
        print("  %s ESTILO_DECISIONES_DIR=%s en env" % ("[dry-run] escribiría" if dry else "✓", ed))

if changed and not dry:
    if os.path.exists(path):
        os.makedirs(respaldo, exist_ok=True)
        shutil.copy2(path, os.path.join(respaldo, "settings.json"))
        print("  · settings.json respaldado en %s/" % respaldo)
    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("  ✓ settings.json actualizado")
elif not changed:
    print("  · settings.json sin cambios")
PY

echo
echo "== Listo. =="
[ "$DRY" -eq 1 ] && echo "Fue un --dry-run: corre ./install.sh sin esa opción para aplicarlo."
[ -d "$RESPALDO" ] && echo "Respaldos de lo reemplazado: $RESPALDO"
echo "Abre una sesión nueva de Claude Code: el hook inyectará tu digest (vacío al inicio)."
echo "Construye tu gemelo con el uso: /cerrar-sesion o /registrar-estilo al cerrar sesiones · /estilo-global para destilar."
