---
description: Registra el estilo de decisión del usuario de la sesión ACTUAL en el doc del proyecto (docs/referencia/estilo-decisiones-usuario.<handle>.md), extrayendo prompt, decisión y patrón, más la auditoría del digest y quién detectó cada error. Captura el Nivel 2 del corpus del gemelo digital.
argument-hint: "[tema corto opcional de la sesión]"
---

# Registrar estilo de decisión (sesión actual)

Capturas, **desde el hilo principal** (tú tienes toda la conversación de esta sesión), cómo decidió el
usuario y por qué, y lo agregas al doc de estilo de ESTE proyecto. Esto NO puede hacerlo un subagente
suelto: solo quien vivió la conversación la ve. Por eso es un comando, no un agente delegado.

Comunícate en **español neutro** (sin voseo).

**Carpeta del corpus:** `~/.claude/estilo-decisiones/` por defecto, o la que fije la variable de entorno
`ESTILO_DECISIONES_DIR`. Abajo se la llama `<corpus>`.

## Paso 0. Resolver el identificador de usuario (por persona)

El corpus es **por persona**: cada dev tiene su propia bitácora en el repo, sin pisar la de otro.

1. Lee el handle de `<corpus>/USER` (una línea, p. ej. `ana`). Si no existe, deriva uno de
   `git config user.name` (normalizado a minúsculas sin espacios) y créalo.
2. La **ruta canónica** de tu bitácora es `docs/referencia/estilo-decisiones-usuario.<handle>.md`.
3. **Auto-migración del nombre legado:** si en el repo existe el archivo antiguo sin handle
   (`docs/referencia/estilo-decisiones-usuario.md`) y aún no existe el tuyo con handle, muévelo primero
   con `git mv docs/referencia/estilo-decisiones-usuario.md docs/referencia/estilo-decisiones-usuario.<handle>.md`
   (así el rename ocurre de forma natural en el flujo solo-doc, sin push fuera de banda).

**Si esta sesión no puede escribir en `<corpus>`** (un hook o un permiso lo bloquea, por ejemplo en una
sesión remota o desatendida con permisos reducidos): igual escribe la bitácora del proyecto (Pasos 1.1,
1.2 y 2 a 4b), salta los pasos que escriben en `<corpus>` (1.3, 5.2, 5.3 y 5.6) y deja al final de la
sub-sección esta línea estándar, para que una sesión con acceso lo ponga al día:

```markdown
> Corpus global pendiente: INDEX.md y PENDING.md no se actualizaron desde esta sesión (sin acceso a la carpeta del corpus). Ponerlos al día desde una sesión con acceso.
```

No intentes rodear el bloqueo.

## Paso 1. Ubicar (o crear) el doc del proyecto

1. Ruta canónica: `docs/referencia/estilo-decisiones-usuario.<handle>.md` (con el handle del Paso 0).
2. Si no existe, créalo con esta estructura (mira `<corpus>/GLOBAL.md` para el tono):
   - Encabezado "# Estilo de decisión del usuario: <Proyecto> (perfil vivo)".
   - Nota de que es Nivel 2 y que el global vive en `<corpus>/GLOBAL.md`.
   - Sección "## Patrones de decisión" (sembrar con el perfil base del GLOBAL si está vacío).
   - Sección "## Bitácora de sesiones".
3. Registrar o actualizar la fila del proyecto en `<corpus>/INDEX.md` (ruta, conteo y fecha). Si el
   proyecto no estaba, agregarlo.

## Paso 2. Extraer la sesión (de la conversación actual)

Recorre la conversación de esta sesión y construye una **sub-sección nueva** en la bitácora:

```markdown
### Sesión YYYY-MM-DD HH:MM a HH:MM (<contexto>): <tema corto>

| # | Prompt del usuario (resumen) | Decisión / elección | Patrón que revela |
|---|---|---|---|
| 1 | ... | ... | ... |
```

Usa `$ARGUMENTS` como tema si se pasó. `<contexto>` dice desde dónde se trabajó (escritorio, remoto,
worktree de tal rama), si aporta.

Reglas de extracción:
- Una fila por **prompt relevante** del usuario (no por cada mensaje trivial). Resume el prompt, no lo
  copies entero.
- "Decisión / elección" = qué eligió, autorizó, refutó o priorizó (incluye respuestas a AskUserQuestion).
- "Patrón que revela" = referencia a los patrones numerados del doc (#1, #4...) o nombre del patrón.
- Captura especialmente: gates que puso, qué autorizó y qué frenó, jerga que pidió aclarar, cuándo
  exigió causa raíz, impacto cross-módulo o verificación contra la fuente de verdad, y dónde delegó.
- Respeta las reglas de escritura del `CLAUDE.md` del usuario en todo lo que escribes aquí (si prohíbe el
  guion largo, ni el encabezado ni las tablas lo llevan).

## Paso 3. Patrones nuevos

Si en la sesión apareció un patrón que NO está en la lista accionable del doc, agregar al final de la
sub-sección un bloque:

```markdown
**Patrones nuevos observados (candidatos a la lista accionable):**
- **<Nombre del patrón>.** <Descripción y evidencia de esta sesión.> Refuerza #N / es nuevo.
```

Si un patrón ya listado se repite con fuerza, anótalo y, si corresponde, **promuévelo** a la lista
accionable de arriba (subir el patrón, no duplicar la bitácora).

## Paso 4. Auditoría del digest (nivel meta: cómo decidió el AGENTE)

La bitácora del Paso 2 registra cómo decidió el **usuario**. Este paso registra el **reverso**: qué gates
del digest inyectado (`GLOBAL-DIGEST.md`) gobernaron los actos del **agente** en esta sesión, y dónde hubo
tensión o desvío. Sirve para auditar si el gemelo está imitando bien al usuario o desviándose: es el lazo
de retroalimentación del sistema.

Agregar, al final de la sub-sección de la sesión, este bloque:

```markdown
**Auditoría del digest (cómo el agente aplicó los gates en esta sesión, nivel meta):**

| Gate del digest | Decisión concreta del agente | ¿Bien aplicado / tensión / desvío? |
|---|---|---|
| #N <nombre> | <qué hizo el agente que ese gate gatilló> | Bien / Tensión #A-vs-#B / Desvío |
```

Reglas de extracción:
- Una fila por gate que **efectivamente** cambió una decisión del agente en la sesión (no listar gates que
  no se ejercieron). Referir el gate por su número del digest.
- Ser **honesto con las tensiones y desvíos**, no solo con los aciertos: si dos gates chocaron (p. ej.
  "verificar contra la fuente" #3 vs "mínimo suficiente" #8) y el agente eligió uno, registrarlo como
  tensión con el resultado. Si el agente se pasó de alcance o saltó un gate, marcarlo como desvío. Un
  registro que solo dice "Bien" en todo no sirve como auditoría.
- Incluir los guardrails ejercidos (p. ej. no tratar notificaciones de fondo como aprobación).

Este bloque es materia prima para el *reflection grounding* del Nivel 3: `/estilo-global` puede citarlo
como evidencia de que un patrón se aplica en la práctica, no solo de que el usuario lo enunció.

## Paso 4b. Registro de errores: **quién los detectó** (obligatorio)

**Por qué existe.** El conteo de "autocorrecciones del agente por sesión" **no sirve como medida de
calidad**, porque lo escribe el propio agente auditado: un modelo que se auto-audita mejor declara más
problemas con la misma cantidad de errores. La única métrica limpia es **quién encontró cada error**. Si
la mayoría los encuentra el usuario, es un problema de calidad. Si la mayoría los encuentra el agente
antes de que el usuario los vea, es capacidad de auto-auditoría, y entonces un número creciente es buena
señal, no mala.

Agregar, después del bloque de auditoría, esta tabla, **una fila por cada error factual del agente en la
sesión, sin excepción**, incluidos los que el usuario nunca vio:

```markdown
**Errores del agente y quién los detectó:**

| # | Error | Detectado por | Cómo se detectó | Momento | Costo |
|---|---|---|---|---|---|
| 1 | <la afirmación falsa o la decisión equivocada> | **<Nombre>** / **agente** | <la fuente o el chequeo que lo delató> | inicio / medio / tarde · ~N MB | ninguno / rehacer doc / llegó al cliente |

**N errores · X detectados por <Nombre> · Y por el agente · tasa N/prompts = 0,NN**
```

`<Nombre>` es la palabra con que esta bitácora ya nombra al usuario: mira la última línea de totales
existente y repite **esa palabra exacta**. Si la bitácora es nueva, usa el nombre con que lo nombra el
`CLAUDE.md` del entorno, o `usuario` si no hay ninguno.

Reglas de extracción (leerlas antes de llenar la tabla):

- **`Detectado por` admite solo dos valores: `<Nombre>` o `agente`.** Si el usuario lo dijo primero es
  suyo, aunque el agente lo hubiera notado después al verificar. Sin crédito parcial: la pregunta es
  quién lo vio primero.
- **Un error corregido por el agente en el mismo turno en que lo cometió NO cuenta** como detección
  propia si nunca salió al usuario. Solo cuenta si ya había sido afirmado.
- **`Cómo se detectó` es el campo más valioso**: nombra el chequeo concreto (una consulta a la fuente, un
  conteo que no cuadraba, dos archivos que pesaban lo mismo). De ahí salen los chequeos que conviene
  volver rutina.
- **`Momento`** ubica el error en la sesión, en fase y en MB del transcript si se puede estimar. Sirve
  para separar dos causas que se confunden: **error de método** (ocurre con contexto fresco, al inicio:
  afirmar sin abrir la fuente) y **error de degradación** (ocurre tarde, con el contexto cargado). La
  mitigación de cada uno es distinta: el primero se arregla con un gate, el segundo cortando la sesión.
- **`Costo`** distingue lo que quedó en el chat de lo que llegó a un artefacto o, lo más caro, salió a un
  tercero.
- La **tasa por prompt** es lo único comparable entre sesiones de largo distinto: dividir por el número
  de filas de la tabla del Paso 2. Un conteo absoluto sube solo porque la sesión fue más larga.

### Contrato de formato (no romperlo)

Scripts de métrica pueden leer la bitácora con expresiones fijas. Mantén siempre:

- la cabecera de cada sesión empezando con `### Sesión AAAA-MM-DD` (lo que sigue en la línea es libre);
- la línea de totales con la forma exacta
  `**N errores · X detectados por <Nombre> · Y por el agente · tasa N/prompts = 0,NN**`.

Si cambias esa forma, cualquier línea base calculada sobre la bitácora se rompe en silencio. Si el repo
trae un script que la lee, revísalo antes de tocar el formato.

### Conflictos de merge en la bitácora

Al resolver un conflicto en este archivo (por ejemplo al integrar un worktree), cada bloque
`### Sesión ...` queda **contiguo**: nunca intercales líneas de dos sesiones. No uses `merge=union` en
`.gitattributes` para la bitácora, porque entrelaza bloques en silencio.

## Paso 5. Cerrar

1. Escribir los cambios en el doc del proyecto (append a la bitácora y promociones a la lista).
2. Actualizar el conteo de sesiones y la fecha en `<corpus>/INDEX.md`.
3. Si el hook de pendientes dejó una entrada para esta sesión en `<corpus>/PENDING.md`, marcarla como
   registrada (o quitarla).
4. Resumir al usuario en 3 a 5 líneas: qué patrones confirmó la sesión y qué patrón nuevo (si hubo).
5. Sugerir correr `/estilo-global` si se acumularon varios patrones nuevos cross-proyecto.
6. **Respaldo del corpus (automático al cierre).** Si `<corpus>` es un repo git, commitea y pushea solo
   los archivos que este comando toca, por ruta explícita (nunca `add -A`):
   ```bash
   ED="${ESTILO_DECISIONES_DIR:-$HOME/.claude/estilo-decisiones}"
   if git -C "$ED" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
     git -C "$ED" add -- INDEX.md PENDING.md
     if ! git -C "$ED" diff --cached --quiet; then
       git -C "$ED" commit -q -m "chore(corpus): registrar-estilo $(date +%F)" && git -C "$ED" push -q
     fi
   fi
   ```
   La bitácora N2 del proyecto se respalda aparte, con el commit solo-doc del propio repo de proyecto.

## Nota sobre privacidad y git

El doc vive en el repo (`docs/`), así que se commitea con el proyecto. Para cambios solo-doc, sigue la
higiene que declare el `CLAUDE.md` del repo (push solo-doc a la rama de trabajo que ahí se indique, o PR
si el repo lo exige). No incluir secretos ni datos sensibles en los resúmenes de prompts.
