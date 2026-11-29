# Gemelo digital de decisión: sistema `estilo-decisiones`

> **Qué es este doc.** Documentación transversal (cross-proyecto) del sistema que captura *cómo decide
> el usuario*, lo destila en un perfil portable y lo **inyecta en cada sesión** para que cualquier agente
> decida en su estilo. Vive en el kit (`docs/`), no en un repo de proyecto, porque describe
> infraestructura que aplica a todos los proyectos por igual.
>
> **Estado:** brazo *pasivo* del gemelo cableado y probado (2026-07-05). Brazo *activo* (supervisor que
> interviene en puntos de decisión) pendiente de diseño, ver §9 y `estilo-decisiones/SUPERVISOR.md`.
>
> **Convención:** este es el índice vivo de "todo lo que construimos" sobre el gemelo. Cada pieza nueva
> se documenta aquí o enlaza desde aquí.

---

## 1. El objetivo (por qué existe)

Meta declarada: **un agente que apoye al usuario en cada sesión o decisión, en cualquier proyecto**, decidiendo
como él en lo conocido y molestándolo solo cuando de verdad corresponde.

El obstáculo estructural: **los modelos no tienen memoria persistente**; cada sesión arranca en blanco
(esto es lo que resuelven `CLAUDE.md`, `.cursorrules`, etc., ver §8). Sin un mecanismo, el usuario tendría que
re-explicar su criterio de decisión en cada sesión y cada proyecto. El sistema `estilo-decisiones` es ese
mecanismo: **convierte decisiones vividas en un perfil reutilizable, y lo devuelve al inicio de cada sesión.**

Distinción clave: esto NO es lo mismo que `CLAUDE.md`:

```
 CLAUDE.md / .cursorrules         estilo-decisiones (gemelo digital)
 ─────────────────────────        ──────────────────────────────────
 QUÉ es el proyecto               CÓMO decide la persona
 stack, comandos, convenciones    gates, criterios, qué automatiza vs frena
 por-repo, se versiona con él      cross-proyecto, entorno personal
 lo escribe el humano a mano       se DESTILA de sesiones reales, se refresca solo
```

---

## 2. Arquitectura en niveles (de lo crudo a lo accionable)

El corpus tiene una jerarquía deliberada, de mucho volumen/poca densidad a poco volumen/alta densidad.
Es el mismo principio que las arquitecturas de memoria de agentes (MemGPT, CoALA, §8): lo caliente y
denso vive "en contexto"; lo frío y voluminoso vive en disco y se sintetiza hacia arriba.

```
                          VOLUMEN        DENSIDAD      ¿EN CONTEXTO?
 ┌──────────────────────────────────────────────────────────────────┐
 │ NIVEL 3: CRUDO                                                     │
 │ transcripts .jsonl de cada sesión         ████████   ·           no │
 │ (~/.claude/projects/**/*.jsonl)           mucho       bruto         │
 ├──────────────────────────────────────────────────────────────────┤
 │ NIVEL 2: POR PROYECTO                                              │
 │ docs/referencia/estilo-decisiones-        ███        ··          no │
 │ usuario.md  (bitácora prompt→decisión→    medio       curado        │
 │ patrón, por repo)                                                   │
 ├──────────────────────────────────────────────────────────────────┤
 │ NIVEL 1: GLOBAL                                                    │
 │ estilo-decisiones/GLOBAL.md               █          ···         no │
 │ (perfil cross-proyecto, deduplicado)      poco        destilado      │
 ├──────────────────────────────────────────────────────────────────┤
 │ NIVEL 0: DIGEST CALIENTE                                           │
 │ estilo-decisiones/GLOBAL-DIGEST.md        ▏          ····     SÍ ✓  │
 │ (~25 líneas accionables, imperativas)     mínimo      accionable     │
 └──────────────────────────────────────────────────────────────────┘
      ▲                                                        │
      └──────────  se sintetiza hacia arriba  ◄────────────────┘
                   se inyecta hacia la sesión  ─────────────►  (Nivel 0)
```

**Por qué el digest (Nivel 0) es una pieza aparte y no `GLOBAL.md` entero:** inyectar cientos de líneas en cada
arranque cuesta tokens en toda sesión de todo proyecto. El digest es la versión "RAM" (≈20 líneas): solo
los gates que **cambian el comportamiento al decidir**. `GLOBAL.md` sigue siendo la fuente para profundizar.

---

## 3. Inventario de archivos (qué influye en el agente)

| Archivo | Nivel / rol | Quién lo ESCRIBE | Quién lo LEE | Cuándo |
|---|---|---|---|---|
| `~/.claude/projects/**/<uuid>.jsonl` | N3 · transcript crudo | Claude Code (runtime) | `/registrar-estilo` (el humano vía agente) | continuo |
| `<repo>/docs/referencia/estilo-decisiones-usuario.md` | N2 · bitácora por proyecto | `/registrar-estilo` | `/estilo-global`; el humano | al cerrar cada sesión relevante |
| `~/.claude/estilo-decisiones/INDEX.md` | registro | `/registrar-estilo`, `/estilo-global` | `/estilo-global` (qué docs leer) | al alta de proyecto / re-síntesis |
| `~/.claude/estilo-decisiones/GLOBAL.md` | N1 · perfil global | agente `estilo-global` | humano; base de la re-síntesis; export a otros agentes | periódico |
| `~/.claude/estilo-decisiones/GLOBAL-DIGEST.md` | N0 · digest caliente | agente `estilo-global` (paso 7) | **hook SessionStart → inyectado en TODA sesión** | cada sesión (lectura) |
| `~/.claude/estilo-decisiones/PENDING.md` | backlog | hooks `SessionEnd` y `PreCompact` (encolan); `/registrar-estilo` (marca ✓) | hook `SessionStart` (cuenta pendientes) | cada cierre/arranque |
| `~/.claude/estilo-decisiones/SUPERVISOR.md` | doctrina (diseño) | humano/agente al diseñar | quien construya el brazo activo | al evolucionar el diseño |
| `~/.claude/hooks/estilo-sessionstart.sh` | motor de inyección | n/a (código) | Claude Code lo ejecuta en `SessionStart` | cada arranque/resume |
| `~/.claude/hooks/estilo-sessionend.sh` | motor de captura | n/a (código) | Claude Code lo ejecuta en `SessionEnd` | cada cierre |
| `~/.claude/hooks/estilo-precompact.sh` | captura antes de compactar | n/a (código) | Claude Code lo ejecuta en `PreCompact` | cada compact |
| `~/.claude/hooks/estilo-guardia-contexto.sh` | guardia de contexto y registro | n/a (código) | Claude Code lo ejecuta en `UserPromptSubmit` | cada turno (imprime solo al cruzar un umbral) |
| `~/.claude/settings.json` | cableado de hooks | humano/agente | Claude Code | al iniciar |
| `~/.claude/commands/registrar-estilo.md` | skill de captura | humano/agente | el agente al invocar `/registrar-estilo` | on-demand |
| `~/.claude/commands/cerrar-sesion.md` + `documentar-sesion.md` | ritual de cierre (orquesta documentar y registrar) | humano/agente | el agente al invocar `/cerrar-sesion` o `/documentar-sesion` | al cortar una sesión |
| `~/.claude/commands/estilo-global.md` + `~/.claude/agents/estilo-global.md` | skill+agente de síntesis | humano/agente | el agente al invocar `/estilo-global` | on-demand |

**Los 3 archivos que realmente "influyen en el agente" en tiempo de ejecución hoy:**
1. `GLOBAL-DIGEST.md`: el perfil que se inyecta (Nivel 0).
2. `estilo-sessionstart.sh`: el que lo inyecta.
3. `settings.json`: el que engancha el hook.
El resto es maquinaria de captura y síntesis que *alimenta* al digest, pero no entra directo al contexto.

---

## 4. Cómo se genera la información (los cuatro procesos)

### 4.1 Captura automática: hook `SessionEnd`

Al cerrar una sesión, un script (cero tokens, shell puro) deja un puntero en `PENDING.md`. No invoca al
modelo; solo anota "esta sesión quedó sin registrar".

```
   [ Sesión termina ]
          │
          ▼
   settings.json  ──► ejecuta hooks/estilo-sessionend.sh
                                     │
                     lee del stdin: cwd, transcript_path, reason
                                     │
                        reason ∈ {clear, compact}? ──sí──► no hace nada
                                     │ no
                                     ▼
              PENDING.md  += "- [ ] <fecha> · <cwd> · <transcript.jsonl>"
```

### 4.2 Captura curada: `/registrar-estilo` (humano en el lazo)

El humano corre `/registrar-estilo`. El agente (que vivió la conversación) extrae la tabla
`prompt → decisión → patrón`, la agrega a la bitácora del proyecto (Nivel 2), promueve patrones repetidos a
la lista accionable, actualiza `INDEX.md` y marca la sesión como registrada en `PENDING.md`.

```
   Humano: /registrar-estilo
          │
          ▼
   Agente (con el hilo en contexto)
     │  1. ubica/crea  docs/referencia/estilo-decisiones-usuario.md   (N2)
     │  2. extrae por cada prompt relevante:  prompt → decisión → patrón(#)
     │  3. detecta patrón nuevo → lo agrega; patrón repetido → lo promueve a "accionable"
     │  4. actualiza  INDEX.md   (conteo + fecha)
     │  5. marca la sesión  [x]  en  PENDING.md
          │
          ▼
   N2 del proyecto enriquecido  +  backlog al día
```

> **Por qué con humano en el lazo:** solo quien vivió la sesión distingue una decisión-doctrina de un
> one-off. Automatizarlo del todo introduciría sesgo/ruido (ver riesgo de osificación, §9).

### 4.3 Síntesis: `/estilo-global` (agente aislado)

Periódicamente, el agente `estilo-global` lee TODAS las bitácoras de proyecto (vía `INDEX.md`), deduplica
por significado, generaliza (quita jerga de dominio), pesa por evidencia (**[fuerte]** si se ve en ≥2
proyectos; **[emergente]** si es de uno) y reescribe `GLOBAL.md`. **Paso 7 (nuevo): regenera el
`GLOBAL-DIGEST.md`** para que el digest caliente nunca contradiga la fuente.

```
   Humano: /estilo-global
          │
          ▼
   Agente estilo-global (aislado, solo archivos)
     │  lee  INDEX.md  ──► N2 de cada proyecto  ──► GLOBAL.md actual
     │        │
     │        ▼
     │   deduplica · generaliza · pesa por evidencia [fuerte]/[emergente]
     │        │
     │        ├──►  reescribe  GLOBAL.md          (N1, perfil completo)
     │        ├──►  regenera   GLOBAL-DIGEST.md   (N0, ~25 líneas)  ◄── mantiene el lazo vivo
     │        └──►  actualiza  INDEX.md
          │
          ▼
   Perfil global + digest coherentes entre sí
```

### 4.4 Inyección: hook `SessionStart`  ◄── **el lazo que faltaba (cableado 2026-07-05)**

Al iniciar/retomar una sesión (en cualquier proyecto), el hook imprime el digest a stdout; Claude Code
inyecta ese stdout como contexto. Además recuerda si el proyecto actual tiene sesiones sin registrar.
En `compact` **también** re-inyecta el digest (desde 2026-08-01: el resumen de compactación no lo
conserva, y antes el agente quedaba sin perfil tras el primer compact).

```
   [ Sesión inicia / resume ]
          │
          ▼
   settings.json ──► ejecuta hooks/estilo-sessionstart.sh
                                     │
                     source == compact? ──sí──► re-inyecta el digest y termina
                                     │ no
             ┌───────────────────────┴───────────────────────┐
             ▼                                                 ▼
   cat GLOBAL-DIGEST.md                          cuenta "[ ]" de este cwd en PENDING.md
   (se inyecta como contexto)                    > 0 ? ──► recordatorio "/registrar-estilo"
             │                                                 │
             └───────────────────┬─────────────────────────────┘
                                 ▼
             El agente arranca con el perfil de decisión PRESENTE
```

---

## 5. El lazo completo (visión de sistema)

```
        ┌────────────────────────────────────────────────────────────────┐
        │                                                                  │
        │   (1) VIVIR                (2) CAPTURAR             (3) SINTETIZAR│
        │   sesión real   ─────►   /registrar-estilo   ─────►  /estilo-    │
        │   (decisiones)           → bitácora N2 por          global       │
        │        ▲                   proyecto                 → GLOBAL.md   │
        │        │                   (SessionEnd encola)      → DIGEST N0   │
        │        │                                                 │        │
        │        │                                                 ▼        │
        │   (5) DECIDIR EN SU ESTILO                      (4) INYECTAR      │
        │   el agente aplica los     ◄──────────────────  SessionStart hook│
        │   gates del digest                              cat DIGEST → ctx  │
        │                                                                  │
        └────────────────────────────────────────────────────────────────┘
                        lazo cerrado, cada vuelta afina el perfil
```

**Antes (hasta 2026-07-04):** existían (1)(2)(3) pero **faltaba (4)** → `GLOBAL.md` era *conocimiento
pasivo*: se escribía pero nunca se leía al decidir. **Ahora:** el hook de `SessionStart` cierra el lazo.

---

## 6. Timeline de una sesión (cómo se siente en la práctica)

```
 t=0    ARRANQUE
        │  hook SessionStart → inyecta DIGEST (≈20 líneas) + recordatorio de pendientes
        │  [el agente ya sabe: "entender antes de construir", "gates antes de lo irreversible", …]
        ▼
 t=…    TRABAJO
        │  el agente propone/decide APLICANDO los gates:
        │    · ¿"crea X"? → primero mapea si existe (gate #1)
        │    · ¿acción irreversible? → confirma antes (gate #2)
        │    · ¿afirmación? → verifica contra la fuente de verdad (gate #3)
        ▼
 t=fin  CIERRE
        │  hook SessionEnd → encola la sesión en PENDING.md  ([ ] pendiente de registrar)
        ▼
 (luego) MANTENIMIENTO
        │  /registrar-estilo  → vuelca la sesión a la bitácora N2, marca [x]
        │  /estilo-global     → re-destila GLOBAL.md + DIGEST (cuando hay varias sesiones nuevas)
        ▼
        el DIGEST de la PRÓXIMA sesión ya incorpora lo aprendido aquí
```

---

## 7. Sesión de origen (qué se construyó el 2026-07-05)

Piezas creadas/modificadas para **cerrar el lazo (4)**:

- **NUEVO** `estilo-decisiones/GLOBAL-DIGEST.md`: digest caliente destilado de `GLOBAL.md`.
- **MOD** `hooks/estilo-sessionstart.sh`: ahora `cat` del digest (salvo `compact`) + recordatorio de pendientes.
- **MOD** `agents/estilo-global.md`: paso 7: regenerar el digest al reescribir `GLOBAL.md` (anti-osificación).
- **MOD** `estilo-decisiones/SUPERVISOR.md`: nota de estado: brazo pasivo cableado.
- **NUEVO** este doc (`~/.claude/docs/gemelo-digital-sistema-estilo-decisiones.md`).

Verificación: hook probado con `source=startup` (imprime digest+recordatorio), `source=compact` (nada),
costo ≈20 líneas, cero tokens propios (es `cat`).

### Cambios posteriores

- **2026-08-01.** `estilo-sessionstart.sh` re-inyecta el digest también en `compact`. Nuevo
  `estilo-precompact.sh` (`PreCompact`): encola la sesión antes de compactar, porque `SessionEnd` omite
  `compact` y las sesiones largas nunca entraban a la cola (en el corpus que originó el kit, la gran mayoría de las sesiones
  quedaba sin registrar). Nuevo `estilo-guardia-contexto.sh` (`UserPromptSubmit`): avisa en el
  turno al cruzar umbrales de contexto o de duración.
- **2026-08-11.** La guardia mide tokens de contexto activo y horas o días de sesión, no MB del
  transcript.
- **2026-11-29.** Rutas con `$HOME` y carpeta del corpus configurable (`ESTILO_DECISIONES_DIR`).
  `install.sh` enlaza por symlink (con respaldo y `--dry-run`) y engancha los cuatro hooks. Se suman
  `/cerrar-sesion` y `/documentar-sesion`, y la guardia opcional `hook-deny-pkill-patron.sh`.

---

## 8. Fundamento teórico y estado del arte

Lo que construimos no es ad-hoc: mapea a patrones bien estudiados de **memoria de agentes** y
**personalización/aprendizaje de preferencias**. Referencias:

### Arquitecturas de memoria de agentes
- **MemGPT / Letta** (Packer et al., 2023, arXiv:2310.08560): jerarquía tipo SO, *core memory* (siempre
  en contexto, "RAM"), *recall* (historial buscable) y *archival* (almacén frío). Nuestro Nivel 0 = core;
  Niveles 1-3 = recall/archival. El agente gestiona su memoria activamente.
- **Generative Agents** (Park et al., 2023, arXiv:2304.03442, Stanford): *memory stream* + **reflection**
  (sintetizar experiencias episódicas en conocimiento semántico) + retrieval por recencia·importancia·
  relevancia. Nuestro `/registrar-estilo` (episodio→patrón) y `/estilo-global` (síntesis) son exactamente
  el paso de *reflexión*.
- **CoALA, Cognitive Architectures for Language Agents** (Sumers, Yao, Narasimhan, Griffiths, 2023,
  arXiv:2309.02427): marco que separa memoria de trabajo / episódica / semántica / procedural y el ciclo
  de decisión. Nuestro esquema por niveles + gates es una instancia práctica.
- **Reflexion** (Shinn et al., 2023, arXiv:2303.11366): refuerzo verbal, el agente escribe lecciones de
  sus fallos y las reusa. Es el principio detrás de "cada sesión afina el perfil".
- **Voyager** (Wang et al., 2023, arXiv:2305.16291): *skill library* que crece con el uso (aprendizaje de
  por vida). Análogo a cómo el corpus de patrones se acumula y se reutiliza.

### Personalización y aprendizaje de preferencias
- **RAG** (Lewis et al., 2020, arXiv:2005.11401): recuperar conocimiento externo y meterlo al contexto; la
  familia a la que pertenece "inyectar el digest".
- **RLHF / InstructGPT** (Ouyang et al., 2022, arXiv:2203.02155) y **Constitutional AI** (Bai et al., 2022,
  Anthropic, arXiv:2212.08073): alinear el comportamiento a preferencias/valores. Nuestro digest es una
  forma *ligera y editable* de alineación por preferencias (sin re-entrenar el modelo).
- **Digital twin** (Michael Grieves, 2002): réplica viva de un sistema que se actualiza con datos reales:
  la metáfora exacta del "gemelo de decisión".

### Panorama vivo (colecciones y encuestas)
- *Awesome-Memory-for-Agents* (Tsinghua C3I), colección curada de papers de memoria para agentes.
- Encuestas/analíticas 2026 sobre arquitecturas de memoria y sus trade-offs (Atlan, Analytics Vidhya).

## 8b. Qué usan las grandes empresas hoy

- **Gartner** renombró su Magic Quadrant a **"Enterprise AI Coding Agents"** (2026), con **Anthropic,
  Cursor, GitHub y OpenAI** como líderes; define la categoría como agentes que "perciben contexto,
  traducen intención humana en planes multi-paso, y ejecutan/verifican en código, tests y artefactos".
- **Archivos de configuración por proyecto** (mismo problema que resolvemos: el modelo no tiene memoria):
  `CLAUDE.md` (Claude Code), `AGENTS.md` (Codex), `GEMINI.md` (Gemini CLI), `.cursorrules` → `.cursor/rules/*.mdc`
  (Cursor), `.github/copilot-instructions.md` + `.github/instructions/*.instructions.md` (Copilot, scoped
  desde jul-2025), `.windsurfrules` (Windsurf).
- **Memoria cross-sesión** como tendencia: memorias guardadas de ChatGPT, bases de conocimiento por proyecto
  de Claude, *Cascade memories* de Windsurf.
- **Cómo encaja lo nuestro:** esas herramientas cubren el eje *"qué es el proyecto"* (reglas por-repo,
  RAG del código). Nuestro sistema cubre el eje **ortogonal y menos explorado**: *"cómo decide la persona"*,
  destilado de sesiones reales y **cross-proyecto**. El digest inyectado es a la *persona* lo que
  `CLAUDE.md` es al *repo*. La diferencia frente al estado del arte comercial es la **reflexión explícita**
  (episodio→patrón→perfil) con humano en el lazo y peso por evidencia, en vez de solo acumular hechos.

---

## 9. Estado actual vs futuro (riesgos y roadmap)

**Hoy (brazo pasivo):** el perfil se inyecta y está presente al decidir. Es un *prior*, no un ejecutor.

**Futuro (brazo activo, `SUPERVISOR.md`):** un supervisor que intervenga en puntos de decisión concretos
("aquí pediría gap-analysis", "esto es irreversible → confirmar"), no solo que esté presente.

Riesgos a gobernar (ya contemplados en el diseño):
1. **Osificación / sesgo de reciente.** Un one-off no es doctrina. Mitigación: peso por evidencia
   ([fuerte]/[emergente]) y el digest se **regenera** desde la fuente, no se edita suelto.
2. **Sesgo de selección.** El registro manual solo captura lo que se recuerda. Mitigación futura:
   `SessionEnd` ya encola TODO en `PENDING.md`; falta reducir la fricción de registrar (auto-borrador).
3. **El gemelo es un prior, no un reemplazo.** Debe *bajar* el umbral de preguntar en lo conocido y
   *subirlo* en lo novedoso/irreversible. Los gates del propio perfil (#2, #3) lo garantizan.
4. **Costo de tokens.** Por eso el Nivel 0 es ≈20 líneas, no el `GLOBAL.md` completo.

Roadmap sugerido (orden de impacto):
```
 [hecho]  Cerrar el lazo pasivo (inyección del digest)              ✓ 2026-07-05
 [next ]  Auto-borrador de la sesión en SessionEnd (menos fricción de /registrar-estilo)
 [next ]  Brazo activo: subagente "supervisor" invocable en puntos de decisión
 [luego]  Métricas: ¿el agente preguntó menos / decidió mejor? (medir el efecto del gemelo)
 [luego]  Export del perfil como system prompt / few-shot para agentes externos
```

---

## 10. Glosario

- **Gemelo digital (de decisión):** réplica viva del criterio del usuario, alimentada por sus sesiones reales.
- **Digest (Nivel 0):** versión caliente y accionable del perfil que se inyecta en cada sesión.
- **Hook:** script que Claude Code ejecuta en un evento (`SessionStart`, `SessionEnd`); su stdout puede
  inyectarse como contexto.
- **Inyección de contexto:** meter texto al contexto del modelo al arranque para que "sepa" algo sin
  re-entrenarlo (familia RAG).
- **Reflexión:** paso de convertir experiencias crudas en patrones/lecciones reutilizables.
- **Peso por evidencia:** [fuerte] = visto en ≥2 proyectos/muchas sesiones; [emergente] = de uno, a confirmar.

---

## Fuentes

- [Agent Memory Architectures: Patterns and Trade-offs (Atlan, 2026)](https://atlan.com/know/agent-memory-architectures/)
- [Architecture and Orchestration of Memory Systems in AI Agents (Analytics Vidhya, 2026)](https://www.analyticsvidhya.com/blog/2026/04/memory-systems-in-ai-agents/)
- [Awesome-Memory-for-Agents (Tsinghua C3I)](https://github.com/TsinghuaC3I/Awesome-Memory-for-Agents)
- [CLAUDE.md, AGENTS.md & Copilot Instructions: Configure Every AI Coding Assistant (DeployHQ)](https://www.deployhq.com/blog/ai-coding-config-files-guide)
- [Personalization in Vibe Coding (Snyk)](https://snyk.io/articles/personalization-vibe-coding/)
- [Gartner "Enterprise AI Coding Agents" Magic Quadrant 2026, cobertura (VentureBeat)](https://venturebeat.com/technology/z-ai-launches-zcode-to-challenge-cursor-claude-code-and-github-copilot-in-ai-coding)
- Papers fundacionales (arXiv): MemGPT 2310.08560 · Generative Agents 2304.03442 · CoALA 2309.02427 · Reflexion 2303.11366 · Voyager 2305.16291 · RAG 2005.11401 · InstructGPT 2203.02155 · Constitutional AI 2212.08073
