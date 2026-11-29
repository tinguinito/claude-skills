---
description: Cierra la sesión de trabajo actual antes de un /clear. Barre todos los proyectos tocados en la conversación, documenta lo que amerite (/documentar-sesion), registra el estilo de decisión (/registrar-estilo), deja la nota de corte, integra el worktree si la sesión trabajó en uno (al final, para que todo lo escrito llegue a la rama principal), y termina con el prompt de continuación o con la confirmación de que el corte puede ser limpio. Se invoca como /cerrar-sesion (pregunta el modo), /cerrar-sesion seguir, o /cerrar-sesion limpio (también "limpia"). También cuando el usuario pide en su propia frase "cierra, documenta y registra esta sesión" o "dame un prompt para seguir" antes de cortar.
argument-hint: "[seguir|limpio]"
---

# Cerrar sesión (ritual previo a /clear)

Este comando **no reemplaza** a `/documentar-sesion` ni a `/registrar-estilo`: los orquesta, porque una
sesión de trabajo real casi nunca tocó un solo proyecto. Documentas y registras **desde el hilo
principal** (solo quien vivió la conversación puede hacerlo bien). No delegues este comando completo a
un subagente suelto.

Comunícate en **español neutro** (sin voseo).

## Paso 0. Resolver el modo

Si `ARGUMENTS` trae `seguir`, `limpio` o `limpia` (sinónimo de `limpio`), úsalo directo. Si viene vacío,
o el usuario solo dijo la frase en prosa ("cierra y documenta", "dame un prompt para seguir"), interpreta
la intención de su frase. Si de verdad es ambigua (nunca mencionó si sigue el mismo tema o cambia a algo
nuevo), pregunta en una línea antes de armar nada.

- **`seguir`**: hay un hilo de trabajo que continúa en la próxima sesión (mismo proyecto, mismas tareas a
  medio camino). Termina con la nota de corte y un prompt de continuación.
- **`limpio`**: la sesión termina de verdad (se acaba el tema, o el próximo trabajo no tiene relación).
  Termina solo confirmando que no queda nada pendiente sin documentar, sin prompt de continuación.

Antes de seguir, lee el `CLAUDE.md` del entorno y el del repo ancla por dos datos opcionales que cambian
los pasos de abajo:

- **Coordinador de sesiones:** si alguno define una sesión coordinadora (con el nombre al que las demás
  le escriben), anótalo para el Paso 4d.
- **Notas de continuación:** si el repo define dónde van las notas de corte o de continuación, usa esa
  ruta en el Paso 4b.

Si ninguno lo define, esos pasos se saltan o usan el valor por defecto que indican.

## Paso 1. Identificar los proyectos tocados en esta sesión

Recorre la conversación (no adivines desde memoria de otras sesiones) y lista cada repo o proyecto donde
esta sesión leyó o escribió algo con sustancia (no cuenta un `cd` de paso ni una lectura que no llevó a
nada). Para cada uno, anota en qué quedó: qué se decidió, qué se commiteó, qué sigue abierto.

## Paso 2. Documentar lo que amerite, proyecto por proyecto

Para cada proyecto de la lista del Paso 1, aplica el **Paso 0 de `/documentar-sesion`** (¿hubo
diagnóstico, decisión no obvia, incidente, o fue solo exploración trivial?), y luego:

- Si amerita doc y esta sesión **no dejó ya un doc o commit equivalente** ahí (revisa antes de duplicar):
  sigue `/documentar-sesion` completo para ese proyecto, respetando su propia convención de carpetas y su
  propia higiene de git.
- Si la sesión ya documentó y commiteó ese proyecto sobre la marcha (caso frecuente: la mayoría del
  trabajo real ya quedó registrado en tableros, PRDs o notas de sesión al momento de hacerlo, no recién
  al cerrar), no dupliques. Confírmalo solo en el resumen del Paso 5.

## Paso 3. Registrar el estilo de decisión (una sola vez, no por proyecto)

`/registrar-estilo` captura el patrón de decisión del **usuario** a través de toda la sesión, no una
bitácora por cada proyecto tocado. Va en el proyecto ancla de la sesión (el repo desde el que arrancó la
sesión), no repartido en cada uno. Ejecuta `/registrar-estilo` una sola vez, cubriendo toda la
conversación desde el último registro. Si la sesión trabaja en un worktree, la bitácora se escribe y se
commitea **en el worktree**: el Paso 4c la lleva a la rama principal junto con todo lo demás. Si la
sesión ya venía con un registro parcial de una vuelta anterior, extiende desde ahí en vez de repetir lo
ya capturado.

## Paso 4. Verificar lo escrito y armar el cierre

### 4a. Verificación común a ambos modos

- Corre `git status` en cada proyecto tocado. No debe quedar nada sin commitear, salvo lo que sea
  deliberado y el usuario lo sepa (dilo explícitamente).
- Relee la fuente de cada cosa que vas a decir que quedó escrita (el archivo, el commit, el tablero): lo
  que se afirma escrito tiene que estar escrito.
- Nada importante puede quedar solo en `/tmp` o en el scratchpad de la sesión: si hay un borrador o un
  resultado ahí, muévelo al repo dueño del tema antes de cortar.

### 4b. Según el modo

**Si el modo es `limpio`:**
- Resume en 3 a 5 líneas qué quedó documentado y registrado.
- Cierra con una frase corta confirmando que el corte puede ser limpio. **No agregues un prompt de
  continuación**: agregar uno cuando no hace falta es el mismo ruido documental que `/documentar-sesion`
  ya advierte evitar.

**Si el modo es `seguir`:**
- Escribe la **nota de corte** en un `.md` del repo dueño del trabajo (la ruta que defina el repo para
  notas de continuación; si no define ninguna, junto a sus notas de sesión o en `docs/sesiones/`). Usa
  este formato fijo:
  1. Nombre de la sesión, carpeta e ID de sesión (si lo conoces).
  2. En qué quedó y qué viene, por cada proyecto con trabajo pendiente (dos o tres líneas cada uno, con
     el próximo paso concreto).
  3. Qué depende del usuario.
  4. Procesos que se caen con un reinicio (servidores, túneles, tareas programadas de la sesión) y cómo
     relanzarlos.
  5. Prompt de continuación: sin relleno ni saludo, porque otra sesión, o esta misma después del
     `/clear`, lo va a leer en frío.
  6. Ruta del archivo.
- Commitea la nota por ruta explícita y verifica con `ls` que el archivo existe donde dices.
- **Pega la nota completa en el chat** (el usuario puede no tener a mano el disco) y, aparte, el prompt
  de continuación en un bloque listo para copiar tal cual como argumento de `/clear <prompt>`.
- Pregunta si lo usa él mismo o si corres algo más antes.

### 4c. Si la sesión trabaja en un worktree, integrarlo a la rama principal

Va **al final**, después de `/registrar-estilo` (Paso 3) y de commitear la nota de corte (4b): si se
integra antes, esos commits quedan en la rama del worktree y no llegan a la rama principal, y en modo
`limpio` la bitácora se escribiría en un worktree ya borrado.

Detecta si el directorio de trabajo es un worktree secundario: `git rev-parse --git-dir` y
`git rev-parse --git-common-dir` dan rutas distintas. Si es así:

1. **En el worktree:** verifica con `git status` que todo lo de los pasos 2, 3 y 4b quedó commiteado por
   ruta explícita (nunca `git add -A`, `git add .` ni `commit -a`).
2. **En el worktree:** `git rebase <rama principal>`. Los conflictos se resuelven ahí, no en la carpeta
   principal. En bitácoras y notas de sesión, cada bloque `### Sesión ...` queda **contiguo**: nunca
   intercales líneas de dos sesiones (no uses `merge=union` para estos archivos, mezcla bloques en
   silencio).
3. **En la carpeta principal:** `git -C <carpeta principal> merge --ff-only <rama del worktree>`.
   - Si otra sesión tiene cambios sin commit en esos mismos archivos, git se niega y no pisa nada:
     avísale a esa sesión (o al usuario) y reintenta.
   - Si el `--ff-only` falla porque la rama principal avanzó entre medio, repite el paso 2.
4. **Push:** según la regla de push del repo y con el OK del usuario; este comando no la cambia.
5. **Cierre del worktree:**
   - con `limpio`: antes de borrar nada, verifica con `git worktree list` y
     `git cherry <rama principal> <rama del worktree>` que no quede ningún commit sin integrar (ninguna
     línea con `+`). Solo entonces `git worktree remove <ruta>` y `git branch -d <rama>`.
   - con `seguir`: el worktree queda, y la próxima integración repite los pasos. La ruta de la nota de
     corte que entregues es la de la carpeta principal, que ya la tiene.

### 4d. Aviso al coordinador (si el entorno define uno)

Si el Paso 0 encontró un coordinador de sesiones, avísale por `SendMessage` (en ambos modos) con la ruta
de la nota de corte o del doc y el commit ya integrado (el rebase del 4c cambia los hashes, así que cita
el de la rama principal). El mensaje es un aviso con la ruta, no la fuente: el contenido vive en el
archivo. Si el coordinador no aparece en `ListAgents`, deja la nota como archivo en el repo del
coordinador (donde su `CLAUDE.md` diga que recibe notas) y díselo al usuario.

## Paso 5. Cerrar

Un mensaje final corto: qué se documentó y dónde, que el estilo quedó registrado, si el worktree se
integró, y el resultado del Paso 4 (la nota y el prompt, o la confirmación de corte limpio). No repitas el
detalle ya dado en el Paso 4.
