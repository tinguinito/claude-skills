# gemelo: tu criterio de decisión, inyectado en cada sesión

Maquinaria portable para construir tu **gemelo digital de decisión** en Claude Code: captura *cómo
decides* en cada sesión, lo destila en un perfil y lo **inyecta al inicio de cada sesión** para que el
agente decida en tu estilo y te pregunte solo cuando corresponde.

> **Cada persona construye el suyo.** Este kit es la *maquinaria*, no un perfil. Al instalarlo arrancas
> con un corpus **vacío** y lo llenas con tu propio uso. No heredas el criterio de nadie más.

## Qué instala

| Pieza | Qué hace |
|---|---|
| `hooks/estilo-sessionstart.sh` | `SessionStart`: inyecta tu digest al iniciar cada sesión, también tras un compact, y recuerda sesiones sin registrar del proyecto. |
| `hooks/estilo-sessionend.sh` | `SessionEnd`: encola cada sesión cerrada como "pendiente de registrar" (cero tokens). |
| `hooks/estilo-precompact.sh` | `PreCompact`: encola la sesión antes de compactar, para que las sesiones largas no se pierdan. |
| `hooks/estilo-guardia-contexto.sh` | `UserPromptSubmit`: avisa en el turno cuando la sesión cruza umbrales de contexto o de duración (máximo 4 avisos por sesión). |
| `hooks/hook-deny-pkill-patron.sh` | Opcional (`--guardia-pkill`): `PreToolUse` sobre Bash que niega `pkill -f`, que mata procesos de otras sesiones de la máquina. Requiere `jq`. Sin la opción, `install.sh` no lo enlaza ni lo engancha. |
| `commands/cerrar-sesion.md` | `/cerrar-sesion [seguir\|limpio]`: ritual antes de `/clear`. Documenta, registra, deja la nota de corte y al final integra el worktree. |
| `commands/documentar-sesion.md` | `/documentar-sesion`: documenta el caso de la sesión (diagnóstico, causa raíz, acción, resultado) en el `docs/` del repo. |
| `commands/registrar-estilo.md` | `/registrar-estilo`: vuelca la sesión actual a tu bitácora por proyecto (Nivel 2), con auditoría del digest y quién detectó cada error. |
| `commands/estilo-global.md` + `agents/estilo-global.md` | `/estilo-global`: destila tu perfil global, el digest y el mapa de evidencias desde las bitácoras. |
| `docs/` | Documentación del sistema y doctrina del supervisor (futuro brazo activo). Se leen desde el kit, no se instalan. |
| `templates/` | Semillas **vacías** del corpus (se copian solo si aún no tienes). |

## Instalación

```bash
git clone https://github.com/tinguinito/claude-skills
cd claude-skills/gemelo
./install.sh --dry-run        # muestra lo que haría, sin tocar nada
./install.sh                  # te pregunta tu handle; o: ./install.sh ana
./install.sh --guardia-pkill  # además engancha la guardia de pkill
```

Qué hace, y es **idempotente**:

1. **Enlaza por symlink** (no copia) los comandos en `~/.claude/commands/`, el agente en
   `~/.claude/agents/` y los hooks en `~/.claude/hooks/`. Así, un `git pull` del kit actualiza todas las
   sesiones. Por eso el clon del kit tiene que quedarse donde lo instalaste.
2. **Respalda antes de reemplazar.** Si en esas rutas ya hay un archivo con el mismo nombre que no es el
   enlace correcto, lo mueve a `~/.claude/respaldos/gemelo-kit/<fecha-hora>/`, fuera de los directorios
   de comandos y skills (un respaldo dentro de esos directorios se cargaría como un comando duplicado).
   `settings.json` también se respalda ahí antes de editarlo.
3. **Siembra el corpus** en `~/.claude/estilo-decisiones/` solo con los archivos que falten: no pisa un
   perfil ya construido.
4. **Engancha los hooks** en `~/.claude/settings.json` sin duplicar. Si un hook del kit ya está enganchado
   desde otra ruta (por ejemplo una copia tuya versionada en otro lado), no agrega un segundo: lo informa
   y te dice qué ruta cambiar si quieres usar el del kit.

Para desinstalar: borra los symlinks y las entradas de `settings.json`, y restaura lo que necesites desde
la carpeta de respaldos.

### Hooks en settings.json (referencia)

Esto es lo que `install.sh` deja en `~/.claude/settings.json`. Sirve también para engancharlos a mano:

```json
{
  "hooks": {
    "SessionStart":     [{ "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/estilo-sessionstart.sh\"" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/estilo-sessionend.sh\"" }] }],
    "PreCompact":       [{ "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/estilo-precompact.sh\"" }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/estilo-guardia-contexto.sh\"" }] }],
    "PreToolUse": [
      { "matcher": "Bash", "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/hook-deny-pkill-patron.sh\"" }] }
    ]
  }
}
```

El bloque `PreToolUse` es opcional (solo con `--guardia-pkill`). Si ya tienes otros hooks en esos eventos,
agrega estos grupos a la lista existente, no la reemplaces.

### Carpeta del corpus en otro lugar

Por defecto el corpus vive en `~/.claude/estilo-decisiones/`. Para usar otra carpeta (por ejemplo un repo
privado tuyo), define `ESTILO_DECISIONES_DIR` al instalar:

```bash
ESTILO_DECISIONES_DIR="$HOME/mi-corpus" ./install.sh
```

`install.sh` la escribe también en el bloque `env` de `settings.json`, para que los hooks, los comandos y
el agente la vean:

```json
{ "env": { "ESTILO_DECISIONES_DIR": "/ruta/a/mi-corpus" } }
```

Si la carpeta del corpus es un repo git, `/registrar-estilo` y `/estilo-global` commitean y pushean sus
cambios al cerrar, por ruta explícita. Ese repo debe ser **privado**: contiene tu perfil.

## Cómo se usa (el lazo)

```
  trabajar  →  /cerrar-sesion (al cortar)  →  /estilo-global (cada tanto)  →  inyección automática
     ▲            └ documenta y registra                                            │
     └──────────────────────── cada vuelta afina tu perfil ────────────────────────┘
```

- **`/cerrar-sesion`**: antes de un `/clear`. Barre los proyectos tocados, corre `/documentar-sesion`
  donde amerite y `/registrar-estilo` una vez, cierra en modo `seguir` (nota de corte y prompt de
  continuación) o `limpio` (también acepta `limpia`) y, si la sesión trabajó en un worktree, lo integra al
  final, para que la bitácora y la nota lleguen a la rama principal.
- **`/registrar-estilo`**: al terminar una sesión con decisiones relevantes, si no usas `/cerrar-sesion`.
  Escribe tu bitácora `docs/referencia/estilo-decisiones-usuario.<handle>.md` en el repo (por persona).
- **`/estilo-global`**: cuando acumulaste varias sesiones. Reescribe `GLOBAL.md`, `GLOBAL-DIGEST.md`
  (el que se inyecta) y `GLOBAL-EVIDENCE.md`.

## Configuración opcional en tu CLAUDE.md

Los comandos leen dos datos del `CLAUDE.md` de tu entorno o del repo. Si no están, esos pasos se saltan.

**Coordinador de sesiones.** Si trabajas con varias sesiones de Claude Code a la vez y una de ellas
coordina a las demás, declárala por nombre. `/cerrar-sesion` le avisa por `SendMessage` con la ruta de la
nota de corte, y si no la encuentra en `ListAgents` deja la nota en el repo del coordinador:

```markdown
## Coordinador de sesiones
La sesión coordinadora se llama `coordinador` en ListAgents y vive en ~/proyectos/coordinador.
Recibe las notas de corte en `sesiones/`.
```

**Notas de continuación.** Si un repo quiere sus notas de corte en una ruta fija, declárala en su
`CLAUDE.md` (por ejemplo: "Las notas de corte de las sesiones van en `docs/sesiones/`"). Si no, se usan
las notas de sesión del repo o `docs/sesiones/`.

**Sesiones sin acceso al corpus.** Si una sesión no puede escribir en la carpeta del corpus (por ejemplo
una sesión remota con permisos reducidos), `/registrar-estilo` igual escribe la bitácora del proyecto y
deja una línea estándar para que una sesión con acceso ponga al día `INDEX.md` y `PENDING.md`;
`/estilo-global` no se lanza ahí.

## Pruebas

Dos scripts reproducen la verificación sin tocar tu entorno (trabajan en carpetas temporales):

```bash
bash pruebas/probar-hooks.sh     # hooks con entradas simuladas (requiere jq y python3)
bash pruebas/probar-install.sh   # install.sh contra un entorno de Claude Code falso
```

`probar-install.sh` comprueba que el `--dry-run` no modifica nada, que lo reemplazado queda respaldado,
que no se duplican hooks ya enganchados, que la guardia de pkill solo se enlaza con `--guardia-pkill` y
que una segunda corrida no cambia nada.

## Arquitectura y fundamento

Ver `docs/gemelo-digital-sistema-estilo-decisiones.md` (niveles, flujos ASCII, literatura: MemGPT,
Generative Agents, CoALA, Reflexion, RAG, Constitutional AI; y qué usan las grandes empresas).

## Privacidad

- Tu corpus personal (`GLOBAL.md`, digest, evidencia, `USER`) vive en tu máquina y **no** se sube con
  este kit.
- Las bitácoras Nivel 2 viven en cada repo de proyecto como `estilo-decisiones-usuario.<handle>.md`
  (una por persona). Son estilo de decisión, no secretos, pero revísalas antes de compartir un repo.
