#!/bin/bash
# Revisar archivos antiguos de Documentos
#
# QUÉ HACE
#   1) Busca en la carpeta Documentos los archivos que no se modifican hace más de 2 años.
#   2) Arma un reporte (se abre en el navegador) con los más pesados primero, el año de
#      cada uno y un resumen por año y por carpeta.
#   3) Si quieres, te muestra una lista para que marques cuáles borrar. Los que elijas van
#      a la Papelera (no se borran para siempre): se pueden recuperar desde la Papelera
#      mientras no la vacíes.
#
# QUÉ NO HACE
#   No abre el contenido de los archivos, no borra nada sin que tú lo marques y lo confirmes,
#   y no sugiere nada de la carpeta "Personal y trámites".
#
# CÓMO SE USA
#   Doble clic. Si macOS pregunta si Terminal puede acceder a Documentos o controlar Finder,
#   responder "OK" (Finder se usa para mandar a la Papelera).
#
# AJUSTES (arriba, a gusto):  ANOS = años sin modificar;  EXCLUIR = carpetas que no se revisan
#
# PRUEBAS
#   CARPETA=/otra/carpeta SIN_PREGUNTAS=1 bash "Revisar archivos antiguos de Documentos.command"

set -u
CARPETA="${CARPETA:-$HOME/Documents}"
ANOS="${ANOS:-2}"
EXCLUIR=("Personal y trámites")
MAX_LISTA=250
LOGDIR="$HOME/Library/Logs/RevisarArchivosAntiguos"
mkdir -p "$LOGDIR"
TMP=$(mktemp -d)
FECHA=$(date +%Y-%m-%d)
INFORME="${INFORME:-$HOME/Desktop/Reporte archivos antiguos de Documentos ($FECHA).html}"

[ -d "$CARPETA" ] || { echo "No encuentro la carpeta: $CARPETA"; exit 1; }
cd "$CARPETA" || exit 1

[ -t 1 ] && clear
echo "=============================================="
echo "  Revisar archivos antiguos de Documentos"
echo "=============================================="
echo "Buscando archivos sin modificar hace más de $ANOS años..."

PRUNE=(-name '*.photoslibrary' -o -name '*.app' -o -name '.*')
for e in "${EXCLUIR[@]}"; do PRUNE+=(-o -name "$e"); done
find . -mindepth 1 \( "${PRUNE[@]}" \) -prune -o -type f -mtime +$((ANOS*365)) \
     ! -name '.DS_Store' ! -name '.localized' -exec stat -f '%z	%m	%N' {} + 2>/dev/null \
  | sort -t$'\t' -k1,1 -rn > "$TMP/lista.tsv"

N=$(wc -l < "$TMP/lista.tsv" | tr -d ' ')
if [ "$N" -eq 0 ]; then
  echo "No hay archivos con más de $ANOS años sin modificar. Nada que revisar."
  [ "${SIN_PREGUNTAS:-0}" = "1" ] || read -r -p "Pulsa Enter para cerrar. " _
  exit 0
fi
TOTAL=$(awk -F'\t' '{s+=$1} END{print s}' "$TMP/lista.tsv")

humano() { awk -v b="$1" 'BEGIN{ if(b>=1073741824) printf "%.1f GB", b/1073741824; else if(b>=1048576) printf "%.0f MB", b/1048576; else printf "%.0f KB", b/1024 }'; }
escapar_html() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# ---------- reporte HTML ----------
{
echo '<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><title>Archivos antiguos de Documentos</title>'
echo '<style>body{font-family:-apple-system,Helvetica,sans-serif;margin:32px;color:#222}h1{font-size:22px}table{border-collapse:collapse;width:100%;margin:12px 0 28px}'
echo 'th,td{border-bottom:1px solid #ddd;padding:6px 10px;text-align:left;font-size:14px}th{background:#f3f3f3}td.n{text-align:right;white-space:nowrap}.s{color:#666}</style></head><body>'
echo "<h1>Archivos de Documentos sin modificar hace más de $ANOS años</h1>"
echo "<p><b>$N archivos</b>, en total <b>$(humano "$TOTAL")</b>. Revisado el $FECHA. Nada se ha borrado.</p>"
echo '<p class="s">Cómo decidir: los de arriba pesan más, así que borrarlos libera más espacio. Para borrar, vuelve a la ventana negra y elige «Elegir cuáles borrar».</p>'
echo '<h2>Por año de última modificación</h2><table><tr><th>Año</th><th>Archivos</th><th>Peso</th></tr>'
awk -F'\t' '{a=strftime("%Y",$2); c[a]++; s[a]+=$1} END{for(k in c) printf "%s\t%d\t%d\n",k,c[k],s[k]}' "$TMP/lista.tsv" 2>/dev/null | sort > "$TMP/anios.tsv"
if [ ! -s "$TMP/anios.tsv" ]; then
  while IFS=$'\t' read -r sz mt nm; do printf '%s\t%s\n' "$(date -r "$mt" +%Y)" "$sz"; done < "$TMP/lista.tsv" \
    | awk -F'\t' '{c[$1]++; s[$1]+=$2} END{for(k in c) printf "%s\t%d\t%d\n",k,c[k],s[k]}' | sort > "$TMP/anios.tsv"
fi
while IFS=$'\t' read -r a c s; do echo "<tr><td>$a</td><td class=\"n\">$c</td><td class=\"n\">$(humano "$s")</td></tr>"; done < "$TMP/anios.tsv"
echo '</table><h2>Por carpeta</h2><table><tr><th>Carpeta</th><th>Archivos</th><th>Peso</th></tr>'
awk -F'\t' '{n=$3; sub(/^\.\//,"",n); if (index(n,"/")>0) n=substr(n,1,index(n,"/")-1); else n="(sueltos en Documentos)"; c[n]++; s[n]+=$1} END{for(k in c) printf "%d\t%d\t%s\n",s[k],c[k],k}' "$TMP/lista.tsv" | sort -rn \
  | while IFS=$'\t' read -r s c k; do echo "<tr><td>$(printf '%s' "$k" | escapar_html)</td><td class=\"n\">$c</td><td class=\"n\">$(humano "$s")</td></tr>"; done
echo '</table><h2>Detalle, del más pesado al más liviano</h2><table><tr><th>Peso</th><th>Última modificación</th><th>Carpeta</th><th>Archivo</th></tr>'
while IFS=$'\t' read -r sz mt nm; do
  rel="${nm#./}"; dir=$(dirname "$rel"); [ "$dir" = "." ] && dir="(raíz)"; base=$(basename "$rel")
  echo "<tr><td class=\"n\">$(humano "$sz")</td><td>$(date -r "$mt" +%Y-%m-%d)</td><td>$(printf '%s' "$dir" | escapar_html)</td><td>$(printf '%s' "$base" | escapar_html)</td></tr>"
done < "$TMP/lista.tsv"
echo '</table></body></html>'
} > "$INFORME"

echo
echo "Encontré $N archivos antiguos que ocupan $(humano "$TOTAL")."
echo "Reporte guardado en el Escritorio: $(basename "$INFORME")"
[ "${SIN_PREGUNTAS:-0}" = "1" ] && { echo "(modo prueba: no se pregunta ni se borra nada)"; exit 0; }
open "$INFORME"

# ---------- elegir qué borrar ----------
# Los textos de AppleScript van en archivos aparte (con comillas simples en el heredoc) y reciben
# los datos por argumentos: así no hay que escapar nada dentro del script de shell.
cat > "$TMP/pregunta.applescript" <<'AS'
on run argv
  try
    set r to button returned of (display dialog (item 1 of argv) buttons {"Cancelar", "Solo ver el reporte", "Elegir cuáles borrar"} default button "Solo ver el reporte" with title "Archivos antiguos" with icon note)
  on error
    set r to "Cancelar"
  end try
  return r
end run
AS
cat > "$TMP/elegir.applescript" <<'AS'
on run argv
  set opciones to paragraphs of (read POSIX file (item 1 of argv) as «class utf8»)
  set elegidas to choose from list opciones with prompt "Marca los archivos que quieres mandar a la Papelera (varios con la tecla Comando). Van del más pesado al más liviano." with title "Elegir cuáles borrar" with multiple selections allowed and empty selection allowed
  if elegidas is false then return ""
  set AppleScript's text item delimiters to linefeed
  return elegidas as text
end run
AS
cat > "$TMP/confirmar.applescript" <<'AS'
on run argv
  try
    set r to button returned of (display dialog (item 1 of argv) buttons {"Cancelar", "Mandar a la Papelera"} default button "Cancelar" with title "Confirmar" with icon caution)
  on error
    set r to "Cancelar"
  end try
  return r
end run
AS
cat > "$TMP/papelera.applescript" <<'AS'
on run argv
  tell application "Finder" to delete POSIX file (item 1 of argv)
end run
AS

RESP=$(osascript "$TMP/pregunta.applescript" "Encontré $N archivos sin modificar hace más de $ANOS años ($(humano "$TOTAL")). Ya abrí el reporte en el navegador. ¿Qué quieres hacer?" 2>/dev/null)
if [ "$RESP" != "Elegir cuáles borrar" ]; then
  echo "Listo. No se borró nada. Puedes volver a correr este archivo cuando quieras."
  exit 0
fi

head -n "$MAX_LISTA" "$TMP/lista.tsv" > "$TMP/top.tsv"
i=0; : > "$TMP/opciones.txt"
while IFS=$'\t' read -r sz mt nm; do
  i=$((i+1)); rel="${nm#./}"
  printf '[%03d] %s | %s | %s\n' "$i" "$(humano "$sz")" "$(date -r "$mt" +%Y)" "$rel" >> "$TMP/opciones.txt"
done < "$TMP/top.tsv"

SEL=$(osascript "$TMP/elegir.applescript" "$TMP/opciones.txt" 2>/dev/null)
[ -n "$SEL" ] || { echo "No marcaste nada. No se borró nada."; exit 0; }

: > "$TMP/borrar.tsv"
while IFS= read -r linea; do
  idx=$(printf '%s' "$linea" | sed -n 's/^\[\([0-9]*\)\].*/\1/p'); [ -n "$idx" ] || continue
  sed -n "$((10#$idx))p" "$TMP/top.tsv" >> "$TMP/borrar.tsv"
done <<< "$SEL"
K=$(wc -l < "$TMP/borrar.tsv" | tr -d ' ')
PESO=$(awk -F'\t' '{s+=$1} END{print s}' "$TMP/borrar.tsv")

OK=$(osascript "$TMP/confirmar.applescript" "¿Mandar $K archivos ($(humano "$PESO")) a la Papelera? Podrás recuperarlos desde la Papelera mientras no la vacíes." 2>/dev/null)
[ "$OK" = "Mandar a la Papelera" ] || { echo "Cancelado. No se borró nada."; exit 0; }

LOG="$LOGDIR/$(date +%Y-%m-%d_%H%M%S).tsv"; movidos=0
while IFS=$'\t' read -r sz mt nm; do
  ruta="$CARPETA/${nm#./}"
  if osascript "$TMP/papelera.applescript" "$ruta" >/dev/null 2>&1; then
    printf '%s\t%s\n' "$sz" "$ruta" >> "$LOG"; movidos=$((movidos+1))
  fi
done < "$TMP/borrar.tsv"
echo
echo "Listo: $movidos archivos están ahora en la Papelera."
echo "Si te arrepientes: abre la Papelera, clic derecho sobre el archivo y «Volver a poner»."
echo "Registro de lo que se mandó: $LOG"
read -r -p "Pulsa Enter para cerrar. " _
