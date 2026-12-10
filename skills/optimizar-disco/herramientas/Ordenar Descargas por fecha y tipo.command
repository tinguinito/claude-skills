#!/bin/bash
# Ordenar Descargas por fecha y tipo
#
# QUÉ HACE
#   Toma lo que está suelto en la carpeta Descargas y lo mueve a carpetas por fecha de
#   descarga (los últimos 3 meses uno por uno, y lo anterior por tramos de antigüedad).
#   Dentro de cada fecha agrupa por tipo: Documentos, Planillas, Imágenes, Videos y audio,
#   Instaladores y comprimidos, Carpetas y Otros.
#
# QUÉ NO HACE
#   No borra nada, no renombra nada y no abre ningún archivo. Solo mueve. Lo que ya está
#   dentro de las carpetas de fecha no se vuelve a tocar.
#
# CÓMO SE USA
#   Doble clic. Si macOS pregunta si Terminal puede acceder a Descargas, responder "OK".
#
# DESHACER
#   Cada corrida deja un registro en ~/Library/Logs/OrdenarDescargas/. Para devolver todo a
#   su lugar:  bash "Ordenar Descargas por fecha y tipo.command" --deshacer
#
# PRUEBAS
#   DESCARGAS=/otra/carpeta SIN_PREGUNTAS=1 bash "Ordenar Descargas por fecha y tipo.command"

set -u
DESCARGAS="${DESCARGAS:-$HOME/Downloads}"
LOGDIR="$HOME/Library/Logs/OrdenarDescargas"
mkdir -p "$LOGDIR"

esperar() { [ "${SIN_PREGUNTAS:-0}" = "1" ] || { echo; read -r -p "$1" _; }; }

# ---------- deshacer ----------
if [ "${1:-}" = "--deshacer" ]; then
  ULT=$(ls -t "$LOGDIR"/*.tsv 2>/dev/null | head -1)
  [ -n "$ULT" ] || { echo "No hay ninguna corrida anterior que deshacer."; exit 1; }
  echo "Voy a devolver los archivos al lugar donde estaban, según: $ULT"
  esperar "Pulsa Enter para continuar (o cierra esta ventana para cancelar). "
  n=0
  while IFS=$'\t' read -r origen destino; do
    if [ -e "$destino" ] && [ ! -e "$origen" ]; then mv -n -- "$destino" "$origen" && n=$((n+1)); fi
  done < "$ULT"
  echo "Listo: $n elementos devueltos a su lugar."
  exit 0
fi

[ -d "$DESCARGAS" ] || { echo "No encuentro la carpeta: $DESCARGAS"; exit 1; }
cd "$DESCARGAS" || exit 1

[ -t 1 ] && clear
echo "=============================================="
echo "  Ordenar Descargas por fecha y tipo"
echo "=============================================="
echo
echo "Carpeta: $DESCARGAS"
echo "Voy a MOVER lo que está suelto a carpetas por fecha y tipo."
echo "No se borra ni se renombra nada."
esperar "Pulsa Enter para empezar (o cierra esta ventana para cancelar). "

# ---------- fechas límite (todas relativas a hoy) ----------
MES=(x Enero Febrero Marzo Abril Mayo Junio Julio Agosto Septiembre Octubre Noviembre Diciembre)
sumar_meses() { date -j -v"$2"m -f %Y-%m-%d "$1" +%Y-%m-%d; }   # $1 = AAAA-MM-DD, $2 = +N o -N
epoca() { date -j -f %Y-%m-%d "$1" +%s; }
HOY=$(date +%s)
M0=$(date +%Y-%m-01)
M1=$(sumar_meses "$M0" -1)
M2=$(sumar_meses "$M0" -2)
T6=$(sumar_meses "$M2" -6)     # 6 meses antes del tercer mes
T12=$(sumar_meses "$T6" -6)
T24=$(sumar_meses "$T12" -12)
nombre_mes() { m=${1:5:2}; echo "${1:0:4}-$m ${MES[10#$m]}"; }
ym() { echo "${1:0:7}"; }
fin() { ym "$(sumar_meses "$1" -1)"; }   # último mes del tramo que termina antes de $1

CARP_M0=$(nombre_mes "$M0"); CARP_M1=$(nombre_mes "$M1"); CARP_M2=$(nombre_mes "$M2")
CARP_T6="$(ym "$T6") a $(fin "$M2") (hace 6 meses)"
CARP_T12="$(ym "$T12") a $(fin "$T6") (hace 1 año)"
CARP_T24="$(ym "$T24") a $(fin "$T12") (hace 2 años)"
CARP_OLD="Anterior a $(ym "$T24") (hace 3 años o más)"
E0=$(epoca "$M0"); E1=$(epoca "$M1"); E2=$(epoca "$M2"); E6=$(epoca "$T6"); E12=$(epoca "$T12"); E24=$(epoca "$T24")

tipo_de() {
  if [ -d "$1" ]; then echo "Carpetas"; return; fi
  ext="${1##*.}"; ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
  [ "$ext" = "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" ] && ext=""
  case "$ext" in
    pdf|doc|docx|pages|txt|rtf|odt|key|ppt|pptx|odp|epub|md) echo "Documentos";;
    xls|xlsx|csv|numbers|ods) echo "Planillas";;
    jpg|jpeg|png|heic|gif|webp|tif|tiff|bmp|svg|raw) echo "Imágenes";;
    mp4|mov|avi|mkv|m4v|mp3|m4a|wav|aac|flac|ogg) echo "Videos y audio";;
    dmg|pkg|zip|rar|7z|gz|tar|iso|exe|app) echo "Instaladores y comprimidos";;
    *) echo "Otros";;
  esac
}

REG="$LOGDIR/$(date +%Y-%m-%d_%H%M%S).tsv"
: > "$REG"
movidos=0; saltados=0
for f in *; do
  [ -e "$f" ] || continue
  # no tocar las carpetas que ya creó este orden, ni lo que se está descargando
  case "$f" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]\ *|Anterior\ a\ *|[1-7]\ -\ *) continue;;
    *.crdownload|*.download|*.part|*.tmp) saltados=$((saltados+1)); continue;;
  esac
  t=$(stat -f %B "$f" 2>/dev/null); [ "${t:-0}" -le 0 ] && t=$(stat -f %m "$f")
  m=$(stat -f %m "$f"); [ $((HOY - m)) -lt 120 ] && { saltados=$((saltados+1)); continue; }   # recién modificado
  if   [ "$t" -ge "$E0" ];  then fecha="$CARP_M0"
  elif [ "$t" -ge "$E1" ];  then fecha="$CARP_M1"
  elif [ "$t" -ge "$E2" ];  then fecha="$CARP_M2"
  elif [ "$t" -ge "$E6" ];  then fecha="$CARP_T6"
  elif [ "$t" -ge "$E12" ]; then fecha="$CARP_T12"
  elif [ "$t" -ge "$E24" ]; then fecha="$CARP_T24"
  else fecha="$CARP_OLD"; fi
  destino_dir="$fecha/$(tipo_de "$f")"
  mkdir -p "$destino_dir" && mv -n -- "$f" "$destino_dir/" && {
    printf '%s\t%s\n' "$DESCARGAS/$f" "$DESCARGAS/$destino_dir/$f" >> "$REG"; movidos=$((movidos+1)); }
done

echo
echo "Listo. Elementos ordenados: $movidos"
[ "$saltados" -gt 0 ] && echo "Dejé $saltados sin mover (descargas en curso o modificados hace un momento)."
echo
echo "Así quedó, de lo más reciente a lo más antiguo:"
for d in */; do
  case "$d" in [0-9][0-9][0-9][0-9]-[0-9][0-9]\ *|Anterior\ a\ *)
    printf '  %-48s %6s archivos  %s\n' "${d%/}" "$(find "$d" -type f | wc -l | tr -d ' ')" "$(du -sh "$d" 2>/dev/null | cut -f1)";; esac
done
echo
echo "Consejo: revisa primero las carpetas más antiguas. Lo que ya no sirva, arrástralo a la Papelera."
echo "Si algo no quedó como querías, se puede deshacer (instrucciones al inicio de este archivo)."
esperar "Pulsa Enter para cerrar. "
