#!/usr/bin/env bash
# Hook SessionStart del gemelo digital.
#   1) Inyecta el digest del perfil de decisión como contexto, para que el agente
#      decida en el estilo del usuario desde el arranque.
#   2) Si hay sesiones sin registrar para ESTE proyecto, lo recuerda.
# Shell puro: cero tokens propios; solo imprime texto que se inyecta como contexto.
#
# Ficha de la regla
#   Nació:          2026-07-05, primera versión del kit.
#   Caso de origen: el criterio del usuario solo vivía en bitácoras que el agente
#                   no leía al arrancar; cada sesión empezaba sin perfil.
#   Tipo:           inyección de contexto (SessionStart).
#   Cambios:        2026-08-01, también se inyecta en source=compact (ver abajo).
#   Última prueba:  2026-11-29, entrada simulada con source=startup y source=compact.
#
# Configuración: la carpeta del corpus es $ESTILO_DECISIONES_DIR si está definida
# (por ejemplo en el bloque "env" de settings.json), o ~/.claude/estilo-decisiones.
input=$(cat)
ED="${ESTILO_DECISIONES_DIR:-$HOME/.claude/estilo-decisiones}"
DIGEST="$ED/GLOBAL-DIGEST.md"
PENDING="$ED/PENDING.md"
PY="$(command -v python3 2>/dev/null || echo /usr/bin/python3)"

source=$(printf '%s' "$input" | "$PY" -c 'import sys,json;print(json.load(sys.stdin).get("source",""))' 2>/dev/null)
cwd=$(printf '%s' "$input"    | "$PY" -c 'import sys,json;print(json.load(sys.stdin).get("cwd",""))' 2>/dev/null)

# 2026-08-01: antes esto hacía `exit 0` en compact, asumiendo que "el contexto ya
# lo trae". Es falso: el compact RESUME la conversación, y el digest inyectado al
# arranque no sobrevive al resumen. Tras el primer compact el agente quedaba
# operando sin gemelo digital (el usuario lo notó: el agente dejaba de aplicar
# gates del digest). Ahora se re-inyecta.
case "$source" in
  compact)
    if [ -f "$DIGEST" ]; then
      printf '## Perfil de decisión re-inyectado tras compact\n\n'
      printf 'El resumen de compactación no conserva el digest; se repone para que los\n'
      printf 'gates sigan vigentes en el resto de la sesión.\n\n'
      cat "$DIGEST"
      printf '\n'
    fi
    exit 0
    ;;
esac

# 1) Digest del perfil de decisión (siempre que exista).
if [ -f "$DIGEST" ]; then
  cat "$DIGEST"
  printf '\n'
fi

# 2) Recordatorio de sesiones sin registrar para este proyecto (líneas "[ ]" con el cwd).
if [ -f "$PENDING" ] && [ -n "$cwd" ]; then
  n=$(grep -F -- "$cwd" "$PENDING" 2>/dev/null | grep -c '\[ \]' || true)
  if [ "${n:-0}" -gt 0 ]; then
    printf 'Recordatorio estilo-decisiones: hay %s sesión(es) anterior(es) de este proyecto sin registrar. Si tuvieron decisiones relevantes, sugiere al usuario correr /registrar-estilo (no lo hagas sin que lo pida).\n' "$n"
  fi
fi
exit 0
