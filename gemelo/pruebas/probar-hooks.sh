#!/usr/bin/env bash
# Prueba los hooks del kit con entradas simuladas, sobre un corpus temporal (no toca tu entorno).
# Uso: bash pruebas/probar-hooks.sh   (requiere jq y python3)
set -u
BASE="$(cd "$(dirname "$0")" && pwd)"
W="$BASE/../hooks"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/ed"
export ESTILO_DECISIONES_DIR="$T/ed"
FALLAS=0
esperar() {  # esperar <descripción> <obtenido> <esperado>
  if [ "$2" = "$3" ]; then echo "  ok    $1"; else echo "  FALLA $1: obtuve '$2', esperaba '$3'"; FALLAS=$((FALLAS+1)); fi
}

echo "--- sintaxis"
for f in "$W"/*.sh; do
  if bash -n "$f"; then echo "  ok    $(basename "$f")"; else FALLAS=$((FALLAS+1)); fi
done

printf '# digest\n1. Verifica\n' > "$T/ed/GLOBAL-DIGEST.md"
python3 - "$T/tr con espacio.jsonl" <<'PY'
import json, sys
L = [{'timestamp': '2026-11-27T10:00:00Z', 'message': {'usage': {'input_tokens': 1000}}},
     {'timestamp': '2026-11-29T12:00:00Z', 'message': {'usage': {'input_tokens': 100, 'cache_read_input_tokens': 600000}}}]
open(sys.argv[1], 'w').write('\n'.join(json.dumps(x) for x in L) + '\n')
PY
J=$(python3 -c 'import json,sys;print(json.dumps({"session_id":"s1","transcript_path":sys.argv[1],"cwd":"/proj/mi repo","reason":"logout","source":"startup"}))' "$T/tr con espacio.jsonl")

echo "--- cola de pendientes (PreCompact dos veces y SessionEnd del mismo transcript: un solo puntero)"
echo "$J" | bash "$W/estilo-precompact.sh"
echo "$J" | bash "$W/estilo-precompact.sh"
echo "$J" | bash "$W/estilo-sessionend.sh"
echo '{"transcript_path":"/t/otro.jsonl","cwd":"/proj/mi repo","reason":"logout"}' | bash "$W/estilo-sessionend.sh"
esperar "transcript con espacio encolado una vez" "$(grep -c 'tr con espacio' "$T/ed/PENDING.md")" "1"
esperar "otro transcript encolado" "$(grep -c 'otro.jsonl' "$T/ed/PENDING.md")" "1"

echo "--- SessionStart inyecta el digest en startup y en compact"
esperar "startup" "$(echo "$J" | bash "$W/estilo-sessionstart.sh" | grep -c 'Verifica')" "1"
esperar "compact" "$(echo '{"source":"compact","cwd":"/p"}' | bash "$W/estilo-sessionstart.sh" | grep -c 'Verifica')" "1"

echo "--- guardia de contexto avisa una sola vez por umbral"
primera=$(echo "$J" | bash "$W/estilo-guardia-contexto.sh" | wc -l | tr -d ' ')
segunda=$(echo "$J" | bash "$W/estilo-guardia-contexto.sh" | wc -l | tr -d ' ')
esperar "primera vez avisa" "$([ "$primera" -gt 0 ] && echo si || echo no)" "si"
esperar "segunda vez calla" "$segunda" "0"

echo "--- guardia de pkill (casos en casos-pkill.txt)"
while IFS= read -r c; do
  r=$(jq -n --arg c "$c" '{tool_input:{command:$c}}' | bash "$W/hook-deny-pkill-patron.sh" | jq -r '.hookSpecificOutput.permissionDecision // "pasa"')
  case "$c" in "pkill node"|"echo pkill -f") e=pasa ;; *) e=deny ;; esac
  esperar "$c" "$r" "$e"
done < "$BASE/casos-pkill.txt"

echo
if [ "$FALLAS" -eq 0 ]; then echo "Todo ok."; else echo "$FALLAS falla(s)."; exit 1; fi
