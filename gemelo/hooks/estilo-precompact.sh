#!/usr/bin/env bash
# Hook PreCompact del gemelo digital: encola la sesión ANTES de que se compacte.
#
# Ficha de la regla
#   Nació:          2026-08-01.
#   Caso de origen: estilo-sessionend.sh descarta reason=compact|clear, así que
#                   las sesiones largas (justo las que más decisiones acumulan)
#                   nunca entraban a la cola de registro. Medido en el corpus que
#                   originó el kit: el 94 % de las sesiones sin registrar.
#   Tipo:           cola de registro (PreCompact, escribe un puntero).
#   Última prueba:  2026-11-29, entrada simulada dos veces con el mismo transcript
#                   (deja un solo puntero).
#
# PreCompact no puede inyectar contexto (solo bloquear), pero sí puede dejar el
# puntero escrito, que es lo único que hace falta para no perder la sesión.
# Shell puro: NO invoca al modelo, cero costo de tokens.
#
# Configuración: la carpeta del corpus es $ESTILO_DECISIONES_DIR si está definida,
# o ~/.claude/estilo-decisiones.
input=$(cat)
ED="${ESTILO_DECISIONES_DIR:-$HOME/.claude/estilo-decisiones}"
PENDING="$ED/PENDING.md"
PY="$(command -v python3 2>/dev/null || echo /usr/bin/python3)"
mkdir -p "$ED"
[ -f "$PENDING" ] || printf '# Sesiones pendientes de registrar (estilo-decisiones)\n\n' > "$PENDING"

IFS=$'\037' read -r cwd tp <<EOF
$(printf '%s' "$input" | "$PY" -c 'import sys,json;d=json.load(sys.stdin);print("\037".join(str(x or "") for x in (d.get("cwd",""),d.get("transcript_path",""),)))' 2>/dev/null)
EOF

# Idempotencia: una sesión puede compactarse varias veces; basta un puntero por transcript.
if [ -n "$tp" ] && grep -qF -- "$tp" "$PENDING" 2>/dev/null; then
  exit 0
fi

mb=""
if [ -n "$tp" ] && [ -f "$tp" ]; then
  mb=$("$PY" -c 'import os,sys;print(f"{os.path.getsize(sys.argv[1])/1048576:.0f}MB")' "$tp" 2>/dev/null)
fi

printf -- '- [ ] %s · %s · %s · pre-compact%s\n' \
  "$(date '+%Y-%m-%d %H:%M')" "${cwd:-?}" "${tp:-?}" "${mb:+ · $mb}" >> "$PENDING"
exit 0
