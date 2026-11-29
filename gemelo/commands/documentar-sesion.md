---
description: Documenta la sesión de trabajo ACTUAL (diagnóstico, causa raíz, acción aplicada, decisiones) en el doc del proyecto que corresponda, siguiendo un patrón de casos, incidentes y backfills generalizable a cualquier repo. Se invoca explícitamente (/documentar-sesion) o cuando el usuario cierra la sesión con frases como "cerremos", "terminemos", "cerremos la sesión", "eso es todo por hoy", "quedamos así".
argument-hint: "[tema corto opcional de la sesión]"
---

# Documentar sesión (sesión actual)

Documentas, **desde el hilo principal** (tú viviste esta conversación; un subagente delegado NO la ve),
lo que pasó en esta sesión de trabajo, y lo dejas en el doc del proyecto que corresponda. Esto complementa
(no reemplaza) `/registrar-estilo`: ese comando captura *cómo decidió el usuario* (perfil de decisión);
este comando captura *qué se investigó, decidió o aplicó* (el caso en sí). Al cerrar la sesión (Paso 5),
este comando invoca `/registrar-estilo` automáticamente cuando corresponde (ver el criterio ahí).

Comunícate en **español neutro** (sin voseo).

## Paso 0. Decidir si esta sesión amerita un doc

No todas las sesiones lo ameritan. Antes de escribir nada, evalúa:

- ¿Hubo un diagnóstico real (causa raíz encontrada), un fix de código, una corrección o backfill de datos,
  una decisión de negocio no obvia, o un incidente operativo?
- ¿O fue solo exploración o preguntas triviales sin acción ni conclusión?

Si es lo segundo, dilo explícitamente ("esta sesión no dejó nada que amerite doc nuevo") y no crees el
archivo. El ruido documental es peor que no documentar. Ante la duda, pregunta en una frase en vez de
asumir.

## Paso 1. Detectar la convención de documentación del PROYECTO

Este comando es global, pero cada repo puede tener su propia convención de carpetas. En orden:

1. Busca en el `CLAUDE.md` del repo una sección tipo "Documentación: dónde va cada doc" o similar
   (regla explícita de carpetas). Si existe, **síguela al pie de la letra**: no la reinventes.
2. Si no hay regla explícita, mira qué carpetas `docs/*` ya existen y con qué nombres (`incidentes/`,
   `despliegue/`, `pendientes/`, `qa/`, `referencia/`, `prd/`, o las que use este repo en particular) e
   infiere por analogía dónde encajaría este caso.
3. Si el repo dueño del tema es obvio, **no preguntes la ubicación**: escribe el `.md` en la carpeta más
   cercana a la convención del repo (si no tiene ninguna carpeta `docs/` tipada, `docs/sesiones/` o junto
   al README) y declara en tu respuesta dónde quedó. Pregunta solo si de verdad no está claro a qué repo
   pertenece el tema. Nunca dejes el doc solo en el scratchpad de la sesión ni en `/tmp`.

Clasifica el tipo de sesión para elegir la carpeta (convención de ejemplo; generaliza por analogía si el
repo usa otros nombres):

| Tipo de sesión | Carpeta típica |
|---|---|
| Incidente o bug operativo con síntoma reportado por un usuario real | `docs/incidentes/` |
| Corrección o backfill de datos en producción (SQL, script, data-op) | `docs/despliegue/` |
| Decisión de producto, spec o alcance de feature | `docs/prd/` |
| Plan o resultado de QA | `docs/qa/` |
| Nota técnica de referencia (arquitectura, convención, cómo funciona) | `docs/referencia/` |
| Bug o mejora pendiente sin resolver aún (queda para después) | `docs/pendientes/` |

## Paso 2. Estructura del doc (patrón recurrente)

Sigue este esqueleto (omite secciones que no apliquen; no fuerces todas si la sesión fue más simple):

```markdown
# <Tipo>: <resumen corto del caso> (<fecha YYYY-MM-DD>)

- **Disparador:** quién reportó o pidió qué, y por qué (1-2 líneas).
- **Relacionado:** enlaces a docs previos sobre el mismo tema, si los hay.

## Diagnóstico y causa raíz
- Evidencia CONCRETA: archivo:línea de código, consulta real ejecutada contra la fuente de verdad
  (no memoria ni inferencia), resultado exacto observado.
- El mecanismo: por qué pasa, no solo la correlación.

## Alcance
- Si afectó a más de un elemento (registros, usuarios, préstamos, pedidos), tabla con los datos
  concretos encontrados al medir el alcance real (no una estimación).

## Acción aplicada
- Qué se ejecutó (SQL, script, PR, comando), en qué entorno, verificado antes y después con los saldos o
  estados reales (no solo "debería quedar así").
- Si hubo un bug encontrado en el camino (p. ej. un script con un error), anótalo con su propia
  referencia (PR, línea corregida).

## Resultado verificado en vivo
- Confirmación real después de la acción (no solo la ejecución sin errores): el caso original ya no
  reproduce.

## Pendientes (si quedó algo abierto)
- Qué falta, para quién, con qué prioridad.

## Referencias
- Archivos de código tocados o relevantes, PRs, docs relacionados.
```

Regla dura: toda afirmación de "esto es la causa" o "esto quedó resuelto" debe estar respaldada por
algo verificado en la sesión (consulta real, log real, resultado de comando), no por inferencia. Si algo
quedó sin verificar, dilo como hipótesis, no como hecho.

Respeta las reglas de escritura del `CLAUDE.md` del usuario y del repo. Si prohíben el guion largo o el
guion medio como inciso, barre el texto antes de escribirlo (un grep de ese carácter sobre el archivo
debe dar cero coincidencias) y usa comas, dos puntos o paréntesis en su lugar.

## Paso 3. Nombrar y escribir el archivo

- Nombre kebab-case descriptivo más fecha: `<carpeta>/<tema-corto>-<YYYY-MM-DD>.md` (mira 2 o 3 archivos
  existentes en la misma carpeta para calzar el estilo de nombres de este repo específico).
- Si ya existe un doc del mismo caso (p. ej. un `docs/pendientes/fix-*.md` abierto en una sesión previa),
  **actualízalo** (marca el estado resuelto, agrega evidencia) en vez de crear uno nuevo redundante. Crea
  uno nuevo aparte solo si registra una ACCIÓN distinta (p. ej. el backfill ejecutado) y conviene dejar
  rastro separado de la ejecución en producción.

## Paso 4. Confirmar y subir

1. Muestra un resumen de 3 a 5 líneas de qué vas a documentar y dónde, antes de escribir, si el alcance no
   es obvio (si ya se venía discutiendo explícitamente en la sesión, puedes proceder directo).
2. Sigue la higiene de git de ESTE repo para cambios solo de documentación (ya la habrás visto operar en la
   sesión, o revisa `CLAUDE.md` y los hooks): en algunos proyectos es push directo a la rama de
   integración sin PR; en otros, todo pasa por PR. Commitea por ruta explícita. Si hay un hook `pre-push`
   que bloquea el push directo y el usuario ya estableció que el bypass (`--no-verify`) es la práctica
   aceptada para cambios solo de documentación en este repo, úsalo; si no es un patrón ya establecido,
   pregunta antes de saltarte un hook.
3. Nunca fuerces push ni saltes hooks en ramas compartidas sin que sea una convención ya confirmada.

## Paso 5. Cerrar

1. Resume al usuario en 2 a 4 líneas qué quedó documentado y en qué archivo.
2. Evalúa si la sesión tuvo decisiones de estilo o gates relevantes (no solo trabajo mecánico): gates de
   autorización, decisiones no obvias, correcciones del usuario sobre tu enfoque, manejo de bloqueos de
   permisos o hooks, alcance de una acción irreversible, etc.
   - Si SÍ hubo eso: invoca `/registrar-estilo` directamente a continuación (encadenado, sin pedir
     confirmación aparte: este encadenamiento es el comportamiento por defecto de este comando).
   - Si la sesión fue trabajo mecánico sin decisiones de estilo notables: dilo explícitamente ("esta
     sesión no tuvo gates ni decisiones que ameriten `/registrar-estilo`") y no lo invoques.
