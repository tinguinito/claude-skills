# Supervisor de decisiones: doctrina (gemelo digital, brazo ejecutor)

> Documento de diseño. Define QUÉ es el supervisor, cómo se conecta con el corpus de
> estilo (`GLOBAL.md`) y cómo se cablea de forma **transversal** (todos los proyectos).
> Es la contraparte en tiempo de ejecución de lo que `/estilo-global` destila en frío.

---

> **Estado (2026-07-05): lazo mínimo cableado.** El corpus dejó de ser 100% pasivo: un
> digest destilado (`GLOBAL-DIGEST.md`) se **inyecta en cada sesión** vía el hook
> `SessionStart` (`hooks/estilo-sessionstart.sh`), y `/estilo-global` lo **regenera** al
> reescribir `GLOBAL.md` (para que no se osifique). Es el "brazo pasivo" del supervisor:
> el perfil ahora está presente al decidir. Falta el brazo *activo* (intervención en
> puntos de decisión concretos) que describe el resto de este doc.

## 0. El problema que resuelve

Hoy el corpus de estilo (`GLOBAL.md`) es **conocimiento pasivo**: describe cómo decide
el usuario, pero no actúa. Cuando un agente o un chat llega a un punto de decisión, hace una
de dos cosas malas:

- **Decide sin criterio** (adivina, y a veces adivina como el usuario NO decidiría), o
- **Pregunta de más** (interrumpe al humano por cosas que el perfil ya resuelve).

El supervisor cierra esa brecha: convierte el perfil en un **delegado** que decide como
el usuario en lo conocido y solo lo molesta cuando de verdad corresponde.

---

## 1. Qué es y qué NO es

**Restricción técnica de base (define todo el diseño):** en Claude Code **no existe un
intercept automático de decisiones**. Ningún agente se pausa solo al decidir para
consultar a un supervisor. La consulta tiene que ser **explícita**: el agente está
instruido para delegar. Por eso un "supervisor que vigila cada decisión en vivo" no es
viable de forma pasiva, sería lento y carísimo (cada decisión = un agente extra
arrancando y leyendo contexto).

De ahí que el supervisor sea **híbrido**, dos capas:

| Capa | Qué es | Cuándo actúa | Costo |
|---|---|---|---|
| **A. Perfil como contexto** | `GLOBAL.md` inyectado en todo agente/chat | Siempre, pasivo | Casi cero |
| **B. Supervisor como gate** | Agente al que se *delega* una decisión dura | Solo cuando un umbral lo dispara | Un agente por consulta |

La capa A resuelve el 80% (decisiones reversibles, de bajo blast radius) sin gastar nada:
el agente ya decide como el usuario porque leyó el perfil. La capa B es para los puntos
duros: ambiguos, irreversibles, cross-módulo, alto blast radius.

**No es:** un vigilante que intercepta todo. **No es:** un autónomo que decide sobre
producción sin gate. **Sí es:** un delegado con un umbral claro y tres salidas.

---

## 2. El corazón: umbral de escalamiento (tres salidas)

El supervisor NO tiene salida binaria (decidir / preguntar). Tiene **tres**, y esto es lo
único que de verdad hay que afinar con el tiempo:

| Salida | Cuándo | Qué hace |
|---|---|---|
| **① Decide** | La decisión es reversible **o** hay precedente claro en el corpus | Resuelve y sigue. No molesta al humano. |
| **② Decide y marca** | Decide, pero asumió algo que el usuario podría querer revisar (precedente parcial, supuesto no confirmado) | Resuelve, **registra el supuesto** en un log para auditoría posterior. Sigue. |
| **③ Escala** | Irreversible **y** sin precedente en el corpus; o contradice una frontera de `GLOBAL.md §3`; o el costo de equivocarse es alto | Para y pregunta al humano vía `AskUserQuestion`. |

### Regla de umbral (forma compacta)

```
irreversible  AND  sin-precedente            → ③ escala
irreversible  AND  con-precedente-fuerte     → ① decide (cita el precedente)
reversible    AND  cualquier-caso            → ① decide  (o ② si asumió algo)
toca frontera explícita de GLOBAL.md §3      → ③ escala SIEMPRE (override)
```

Los dos ejes vienen directo del corpus del usuario:
- **"El costo es el blast radius, no el tamaño del cambio"** (`GLOBAL.md §1`) → eje
  *reversibilidad / impacto*.
- **"Dónde traza fronteras (qué NO automatiza)"** (`GLOBAL.md §3`) → lista de **overrides
  duros**: cualquier decisión que caiga ahí escala sí o sí, sin importar el blast radius.
  (Ej. típicos del perfil: escritura/ejecución sobre PRD, envío de correos con
  credenciales, abrir PR sin describirlo antes.)

### Ejemplo (una plataforma de facturación ficticia, para fijar la idea)

- *"¿const o let aquí?"* → ① decide (reversible, trivial).
- *"¿este campo nuevo de cliente lo agrego también al mapper whitelist?"* → ① decide,
  hay precedente fuerte en el perfil (impacto conocido y documentado).
- *"¿corrijo el saldo por SQL directo a PRD o espero al release?"* → ③ escala (frontera
  §3: escritura sobre PRD nunca es automática).

---

## 3. Arquitectura transversal (dónde vive cada pieza)

Todo cuelga de `~/.claude/`, que es la capa que aplica a TODOS los proyectos. Nada de
esto vive en un repo concreto.

```
~/.claude/
├── CLAUDE.md                        # +sección que declara la doctrina (para que todo proyecto la "vea")
├── estilo-decisiones/
│   ├── GLOBAL.md                    # [existe] perfil, fuente de verdad del criterio
│   ├── INDEX.md                     # [existe] índice de proyectos
│   ├── SUPERVISOR.md                # [este doc] la doctrina
│   └── decisiones-log.md            # [nuevo] bitácora de lo que el supervisor decidió (salidas ① y ②)
├── agents/
│   ├── estilo-global.md             # [existe]
│   └── supervisor.md                # [nuevo] el agente delegado (capa B)
└── commands/
    ├── registrar-estilo.md          # [existe]
    ├── estilo-global.md             # [existe]
    └── consultar-supervisor.md      # [nuevo, opcional] invocación manual del gate
```

**Por qué transversal funciona:** `~/.claude/CLAUDE.md` se carga como instrucción global
en cualquier proyecto, y `~/.claude/agents/` expone el agente en cualquier proyecto. Así
que basta con declarar la doctrina una vez ahí y el supervisor está disponible en todos
lados, igual que hoy lo está `/estilo-global`.

---

## 4. Cómo se conecta con el corpus (el bucle completo)

El supervisor **no inventa criterio**: lo lee de `GLOBAL.md` y devuelve decisiones que
luego *re-alimentan* el corpus. Es el mismo loop que ya tienes con `/registrar-estilo`,
pero capturando las decisiones del **delegado**, no solo las del humano.

```
   GLOBAL.md  ──(criterio)──►  SUPERVISOR  ──decide──►  agente/chat sigue
       ▲                           │
       │                           ├─ salida ① / ②  ──►  decisiones-log.md
       │                           └─ salida ③      ──►  AskUserQuestion (humano)
       │                                                      │
       │                                                      ▼
   /estilo-global  ◄──(re-síntesis)──  /registrar-estilo  ◄── decisión humana + log
```

1. El supervisor lee `GLOBAL.md` para decidir.
2. Cada decisión ① y ② queda en `decisiones-log.md` (qué decidió, con qué precedente,
   qué supuso).
3. `/registrar-estilo` incorpora esas entradas (y las escaladas resueltas por el humano)
   al doc del proyecto.
4. `/estilo-global` re-sintetiza `GLOBAL.md`, afinando el umbral con la evidencia nueva.

Así el supervisor **mejora solo** con el uso: cada escalada que el humano resuelve se
vuelve precedente, y la próxima vez ya decide solo.

---

## 5. El riesgo a vigilar

Un supervisor con criterio mediocre es **peor** que no tenerlo: da falsa confianza y
decide mal en silencio. Mitigaciones, todas ya en el diseño:

- **Nace alimentado del corpus**, no de la nada (lee `GLOBAL.md`).
- **Registra todo lo que decide** (`decisiones-log.md`) para que sea auditable.
- **Sesga a escalar ante la duda**: si no hay precedente claro y es irreversible, ③. El
  default es la prudencia, no la autonomía.
- **Overrides duros de §3 son inviolables**: nunca decide solo sobre lo que el perfil
  marca como frontera (PRD, credenciales, etc.).

---

## 6. Plan de implementación (gated: pendiente de tu OK)

Lo de este doc es el **diseño**. Construir las piezas activas toca tu capa global, así que
va con gate (tu estilo: escritura sensible con confirmación). Propuesta, en orden:

1. **`agents/supervisor.md`**: el agente delegado, que lee `GLOBAL.md`, aplica el umbral de
   §2, devuelve `① decide | ② decide-y-marca | ③ escala` con el precedente citado, y
   escribe en `decisiones-log.md`.
2. **`estilo-decisiones/decisiones-log.md`**: el archivo de bitácora (plantilla vacía).
3. **`CLAUDE.md` (global)**: sección corta que declara la doctrina para que todos los
   agentes/chats sepan: *"ante una decisión dura, delega en el supervisor según
   `SUPERVISOR.md §2`"*.
4. **`commands/consultar-supervisor.md`** *(opcional)*: para invocar el gate a mano.

Decisión abierta para ti (es justo el tipo de cosa que el supervisor escalaría 🙂): el
paso 3 hace que **todo** agente intente delegar las decisiones duras. ¿Lo quieres activo
de entrada en todos los proyectos, o primero en modo manual (solo `/consultar-supervisor`)
para calibrar el umbral antes de soltarlo?
