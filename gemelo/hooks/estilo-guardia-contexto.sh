#!/usr/bin/env bash
# Hook UserPromptSubmit del gemelo digital: guardia de contexto y de registro.
#
# Ficha de la regla
#   Nació:          2026-08-01.
#   Caso de origen: el digest se inyecta en SessionStart, al comienzo del contexto.
#                   En sesiones de varios días compite con megas de material
#                   reciente, y tras un compact ya no está. Medido en el corpus que
#                   originó el kit: el 94 % de las sesiones sin registrar, y un
#                   agente que no aplicaba gates que "tenía" pero no veía.
#   Tipo:           aviso en el turno (UserPromptSubmit, inyecta texto).
#   Cambios:        2026-08-11, mide tokens de contexto y duración en vez de MB.
#   Última prueba:  2026-11-29, transcript simulado de 50 h y 600k tokens.
#
# UserPromptSubmit es el ÚNICO evento cuyo stdout se inyecta pegado al turno
# actual, o sea en la posición de mayor atención. Por eso el aviso va acá y no
# en SessionStart.
#
# Se emite SOLO al cruzar un umbral nuevo (máximo 4 veces por sesión), para no
# gastar tokens ni volverse ruido que se aprende a ignorar.
# Shell puro: NO invoca al modelo.
#
# Revisión 2026-08-11, por dos hallazgos medidos:
#
# 1. El MB del transcript era la métrica equivocada. Una sesión de 5,3 MB (nunca
#    cruzó el umbral de 8 MB) llegó a 571.557 tokens de contexto activo, el 57 %
#    de la ventana. El MB serializa todo el historial con sus tool results; el
#    contexto activo es lo que viaja en cada request. No correlacionan. Ahora se
#    lee el `usage` real de los requests del transcript.
#
# 2. La recomendación de compactar estaba desalineada con el criterio del usuario:
#    el compact hereda la degradación. La recomendación principal pasó a ser
#    /clear con prompt de continuación (o /cerrar-sesion seguir), y el compact
#    solo se sugiere cuando no arrastra días: mucho volumen en pocas horas.
#
# Y se agregó un segundo eje, porque miden riesgos distintos:
#    - tokens de contexto: degradación de atención y latencia (medida: la mediana
#      de respuesta subió de 15,3 s a 24,0 s entre la primera y la segunda mitad
#      de esa misma sesión, +57 %).
#    - horas y cruces de medianoche: pérdida de registro y de la noción de "hoy".
#      Una sesión de 85,5 h tenía solo 4,6 MB: por volumen no habría avisado nunca.
#
# Configuración: la carpeta del corpus es $ESTILO_DECISIONES_DIR si está definida,
# o ~/.claude/estilo-decisiones. Los umbrales asumen una ventana de 1M tokens.
input=$(cat)
ED="${ESTILO_DECISIONES_DIR:-$HOME/.claude/estilo-decisiones}"
ESTADO_DIR="$ED/.guardia"
PENDING="$ED/PENDING.md"
PY="$(command -v python3 2>/dev/null || echo /usr/bin/python3)"
mkdir -p "$ESTADO_DIR"

IFS=$'\037' read -r sid tp cwd <<EOF
$(printf '%s' "$input" | "$PY" -c 'import sys,json;d=json.load(sys.stdin);print("\037".join(str(x or "") for x in (d.get("session_id","x"),d.get("transcript_path",""),d.get("cwd",""))))' 2>/dev/null)
EOF

[ -n "$tp" ] && [ -f "$tp" ] || exit 0
sid="${sid:-x}"

# Contexto activo real y antigüedad de la sesión, en una sola pasada por el
# transcript. Devuelve: <miles_de_tokens> <horas> <dias_distintos>
read -r ktok horas dias <<EOF
$("$PY" - "$tp" <<'PY' 2>/dev/null
import json,sys,datetime
ruta=sys.argv[1]
tok=0; ts=[]
try:
    with open(ruta, errors="replace") as fh:
        for ln in fh:
            if '"timestamp"' not in ln: continue
            try: o=json.loads(ln)
            except Exception: continue
            t=o.get("timestamp")
            if t: ts.append(t)
            u=((o.get("message") or {}).get("usage")) or {}
            if u:
                v=(u.get("input_tokens") or 0)+(u.get("cache_read_input_tokens") or 0)+(u.get("cache_creation_input_tokens") or 0)
                if v>tok: tok=v          # el pico, no el último: el último puede ser un turno corto
except Exception:
    print("0 0 0"); raise SystemExit
if not ts:
    print("0 0 0"); raise SystemExit
ts.sort()
f=lambda s: datetime.datetime.fromisoformat(s.replace("Z","+00:00"))
h=(f(ts[-1])-f(ts[0])).total_seconds()/3600
print(int(tok/1000), int(h), len({x[:10] for x in ts}))
PY
)
EOF

ktok=${ktok:-0}; horas=${horas:-0}; dias=${dias:-0}
case "$ktok$horas$dias" in ''|*[!0-9]*) exit 0 ;; esac

# Umbrales sobre la ventana de 1M tokens, calibrados con una sesión real de
# pico 571k (57 %) que tuvo 13 errores factuales.
if   [ "$ktok" -ge 700 ]; then nivel=4; etiqueta="CRÍTICO";  pct="70%"
elif [ "$ktok" -ge 550 ]; then nivel=3; etiqueta="ALTO";     pct="55%"
elif [ "$ktok" -ge 400 ]; then nivel=2; etiqueta="AVANZADO"; pct="40%"
elif [ "$ktok" -ge 250 ]; then nivel=1; etiqueta="MEDIO";    pct="25%"
else nivel=0
fi

# Eje temporal, independiente del volumen: 3+ días o 36+ horas ya es riesgo de
# registro aunque el contexto vaya liviano.
nivel_t=0
if   [ "$dias" -ge 3 ] || [ "$horas" -ge 36 ]; then nivel_t=2
elif [ "$dias" -ge 2 ] || [ "$horas" -ge 18 ]; then nivel_t=1
fi
[ "$nivel_t" -gt "$nivel" ] && { nivel=$nivel_t; etiqueta="POR DURACIÓN"; pct="${ktok}k"; }
[ "$nivel" -ge 1 ] || exit 0

marca="$ESTADO_DIR/$sid.nivel"
previo=$(cat "$marca" 2>/dev/null || echo 0)
[ "$nivel" -gt "$previo" ] || exit 0
printf '%s' "$nivel" > "$marca"

# `grep -c` imprime 0 Y sale con código 1 cuando no hay matches, así que un
# `|| echo 0` duplicaba el valor ("0\n0"). Se usa `|| true` y default aparte.
sin_registrar=$(grep -c '^- \[ \]' "$PENDING" 2>/dev/null || true)
sin_registrar=${sin_registrar:-0}

# En un worktree de Claude Code el cwd es <repo>/.claude/worktrees/<rama>, que no
# calza con la ruta del proyecto registrada en PENDING. Se recorta a la raíz.
raiz="${cwd%%/.claude/worktrees/*}"
del_proyecto=0
if [ -n "$raiz" ]; then
  del_proyecto=$(grep '^- \[ \]' "$PENDING" 2>/dev/null | grep -cF -- "$raiz" || true)
  del_proyecto=${del_proyecto:-0}
fi

# La recomendación depende de QUÉ está alto.
if [ "$dias" -ge 2 ] || [ "$horas" -ge 24 ]; then
  corte="**/clear con un prompt de continuación** (o /cerrar-sesion seguir). La sesión
   ya arrastra ${dias} día(s) y ${horas} h: un compact heredaría la degradación en vez
   de sacarla. Si el tema sigue, redacta ANTES el prompt de arranque de la próxima
   sesión (qué se estaba haciendo, dónde quedó, cuál es el siguiente paso, qué
   archivos importan) y después /clear. Si el tema cambia, /clear pelado."
else
  corte="**Compactar puede servir acá**, y es la excepción: mucho volumen (${ktok}k tokens)
   en pocas horas (${horas} h), sin días arrastrados. Si igual se siente pérdida de foco,
   /clear con prompt de continuación es más seguro."
fi

cat <<TXT

GUARDIA DE CONTEXTO: nivel $etiqueta · contexto activo ~${ktok}k tokens ($pct de 1M) · ${horas} h · ${dias} día(s)

Tres cosas que se le avisan al usuario sin que él tenga que notarlas:

1. **Registro pendiente.** Hay $sin_registrar sesiones sin registrar en total
   ($del_proyecto de este proyecto) en estilo-decisiones/PENDING.md. Si esta sesión
   tuvo decisiones, gates o correcciones, corresponde **/registrar-estilo (o
   /cerrar-sesion) ANTES de cortar**: después se pierde fidelidad, y con /clear se
   pierde del todo.

2. **Cómo cortar.** $corte

3. **Riesgo de degradación, mientras la sesión siga.** A este largo el digest del
   gemelo quedó sepultado al inicio del contexto. Antes de afirmar cifras, nombres
   de campo o fechas: leerlas de la fuente EN ESTE TURNO, no de memoria. Un cero o
   un vacío inesperado es pipeline roto hasta probar lo contrario.

Regla: **a la segunda afirmación factual propia corregida**, decírselo al usuario
y proponer el corte, sin esperar a que él lo note. Y al registrar, anotar QUIÉN
detectó cada error (el usuario o el agente): el conteo propio no mide calidad, la
autoría de la detección sí.
TXT
exit 0
