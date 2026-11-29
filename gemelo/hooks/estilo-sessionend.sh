#!/usr/bin/env bash
# Hook SessionEnd del gemelo digital: encola la sesión recién cerrada como
# "pendiente de registrar". Shell puro: NO invoca al modelo, cero costo de
# tokens. Solo escribe un puntero en PENDING.md.
#
# Ficha de la regla
#   Nació:          2026-07-05, primera versión del kit.
#   Caso de origen: las sesiones con decisiones se cerraban sin que nadie
#                   recordara registrarlas; hacía falta una cola sin costo.
#   Tipo:           cola de registro (SessionEnd, escribe un puntero).
#   Cambios:        2026-11-29, rutas con $HOME, idempotencia por transcript.
#   Última prueba:  2026-11-29, entrada simulada con reason=logout y reason=clear.
#
# Qué NO encola: reason=clear y reason=compact. Un compact lo encola antes
# estilo-precompact.sh (PreCompact), así que una sesión larga no se pierde por
# compactarse. Un /clear se omite a propósito: el flujo esperado es correr
# /cerrar-sesion (que registra) antes del /clear. Si se quiere encolar también
# los /clear, basta quitar "clear" del case de abajo.
#
# Configuración: la carpeta del corpus es $ESTILO_DECISIONES_DIR si está definida,
# o ~/.claude/estilo-decisiones.
input=$(cat)
ED="${ESTILO_DECISIONES_DIR:-$HOME/.claude/estilo-decisiones}"
PENDING="$ED/PENDING.md"
PY="$(command -v python3 2>/dev/null || echo /usr/bin/python3)"
mkdir -p "$ED"
[ -f "$PENDING" ] || printf '# Sesiones pendientes de registrar (estilo-decisiones)\n\n' > "$PENDING"

IFS=$'\037' read -r reason cwd tp <<EOF
$(printf '%s' "$input" | "$PY" -c 'import sys,json;d=json.load(sys.stdin);print("\037".join(str(x or "") for x in (d.get("reason",""),d.get("cwd",""),d.get("transcript_path",""),)))' 2>/dev/null)
EOF

case "$reason" in
  clear|compact) exit 0 ;;
esac

# Idempotencia: si PreCompact ya dejó el puntero de este transcript, no se duplica.
if [ -n "$tp" ] && grep -qF -- "$tp" "$PENDING" 2>/dev/null; then
  exit 0
fi

printf -- '- [ ] %s · %s · %s\n' "$(date '+%Y-%m-%d %H:%M')" "${cwd:-?}" "${tp:-?}" >> "$PENDING"
exit 0
