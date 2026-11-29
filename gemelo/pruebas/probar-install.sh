#!/usr/bin/env bash
# Prueba install.sh contra un entorno de Claude Code falso en un directorio temporal (no toca el tuyo).
# Uso: bash pruebas/probar-install.sh   (requiere python3)
set -u
BASE="$(cd "$(dirname "$0")" && pwd)"
KIT="$(cd "$BASE/.." && pwd)"
CH="$(mktemp -d)"
trap 'rm -rf "$CH"' EXIT
FALLAS=0
esperar() {  # esperar <descripción> <obtenido> <esperado>
  if [ "$2" = "$3" ]; then echo "  ok    $1"; else echo "  FALLA $1: obtuve '$2', esperaba '$3'"; FALLAS=$((FALLAS+1)); fi
}

mkdir -p "$CH/commands" "$CH/hooks"
echo "version vieja" > "$CH/commands/registrar-estilo.md"
echo "guardia propia" > "$CH/hooks/hook-deny-pkill-patron.sh"
cat > "$CH/settings.json" <<'JSON'
{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"bash /otra/ruta/hooks/estilo-sessionstart.sh"}]}]},"model":"x"}
JSON
export CLAUDE_HOME="$CH"
unset ESTILO_DECISIONES_DIR || true

echo "--- dry-run no modifica nada"
antes=$(cd "$CH" && find . | sort; cat settings.json)
bash "$KIT/install.sh" --dry-run prueba >/dev/null
despues=$(cd "$CH" && find . | sort; cat settings.json)
esperar "entorno intacto" "$([ "$antes" = "$despues" ] && echo si || echo no)" "si"

echo "--- instalación sin --guardia-pkill"
bash "$KIT/install.sh" prueba >/dev/null
esperar "comando reemplazado por symlink" "$(readlink "$CH/commands/registrar-estilo.md")" "$KIT/commands/registrar-estilo.md"
esperar "comando viejo respaldado" "$(cat "$CH"/respaldos/gemelo-kit/*/commands/registrar-estilo.md)" "version vieja"
esperar "hook de pkill existente intacto" "$(cat "$CH/hooks/hook-deny-pkill-patron.sh")" "guardia propia"
esperar "SessionEnd enlazado" "$(readlink "$CH/hooks/estilo-sessionend.sh")" "$KIT/hooks/estilo-sessionend.sh"
esperar "SessionStart no duplicado" "$(grep -o 'estilo-sessionstart.sh' "$CH/settings.json" | wc -l | tr -d ' ')" "1"
esperar "PreToolUse no enganchado" "$(grep -c PreToolUse "$CH/settings.json")" "0"
esperar "USER" "$(cat "$CH/estilo-decisiones/USER")" "prueba"

echo "--- segunda corrida con --guardia-pkill"
bash "$KIT/install.sh" --guardia-pkill prueba >/dev/null 2>&1
esperar "hook de pkill enlazado" "$(readlink "$CH/hooks/hook-deny-pkill-patron.sh")" "$KIT/hooks/hook-deny-pkill-patron.sh"
esperar "PreToolUse enganchado una vez" "$(grep -o 'hook-deny-pkill-patron.sh' "$CH/settings.json" | wc -l | tr -d ' ')" "1"

echo "--- tercera corrida (idempotente)"
s1=$(cat "$CH/settings.json")
bash "$KIT/install.sh" --guardia-pkill prueba >/dev/null 2>&1
esperar "settings.json sin cambios" "$([ "$s1" = "$(cat "$CH/settings.json")" ] && echo si || echo no)" "si"
esperar "settings.json es JSON válido" "$(python3 -c 'import json,sys; json.load(open(sys.argv[1])); print("si")' "$CH/settings.json")" "si"

echo
if [ "$FALLAS" -eq 0 ]; then echo "Todo ok."; else echo "$FALLAS falla(s)."; exit 1; fi
