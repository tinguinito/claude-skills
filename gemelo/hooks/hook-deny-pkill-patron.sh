#!/bin/bash
# Hook PreToolUse sobre Bash: bloquea `pkill -f` (o `pkill --full`) en posición de comando.
#
# Ficha de la regla
#   Nació:          2026-11-25.
#   Caso de origen: incidente real: un agente corrió `pkill -f '<patrón>'` para
#                   reiniciar su propio servidor y mató los procesos de otras
#                   sesiones de la misma máquina que calzaban con el patrón.
#   Tipo:           denegación (PreToolUse, matcher Bash).
#   Última prueba:  2026-11-29, entrada simulada con `pkill -f x`, `sudo pkill --full x`,
#                   `ls; pkill -f x` (deniega) y `pkill node`, `echo pkill -f` (deja pasar).
#
# Los procesos se matan por PID o por el puerto propio: lsof -ti :<puerto>, con ps -p antes.
# Fail-open: si no se puede leer el comando, deja pasar (no es un hook de seguridad de datos).
# Requiere jq.
#
# Es una guardia para sesiones concurrentes, independiente del gemelo digital: el
# install.sh solo la engancha con --guardia-pkill.
set -uo pipefail

INPUT="$(cat)"
COMMAND="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)"

if [ -z "$COMMAND" ]; then
  echo '{}'
  exit 0
fi

PATTERN='(^|[;&|(]|\$\()[[:space:]]*(sudo[[:space:]]+)?pkill([[:space:]]+-[[:alnum:]]+)*[[:space:]]+(-[[:alnum:]]*f[[:alnum:]]*|--full)([[:space:]]|$)'

if printf '%s\n' "$COMMAND" | grep -Eq -- "$PATTERN"; then
  jq -n --arg reason "pkill -f mata por patrón los procesos de TODAS las sesiones de la máquina que calcen con él, no solo los tuyos. Mata solo tus procesos: por PID, o por tu puerto con lsof -ti :<puerto>, imprimiendo ps -p <pid> -o pid,command antes." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
fi

echo '{}'
exit 0
