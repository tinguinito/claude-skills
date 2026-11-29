---
description: Re-sintetiza el perfil de decisión cross-proyecto (gemelo digital) en ~/.claude/estilo-decisiones/GLOBAL.md, leyendo todos los docs de estilo por proyecto. Disponible en todos los proyectos.
---

# Re-sintetizar el perfil de decisión global

Dispara el subagente `estilo-global`, que lee todos los docs de estilo por proyecto (Nivel 2) y reescribe
`GLOBAL.md` (Nivel 3, el gemelo digital) en la carpeta del corpus: `~/.claude/estilo-decisiones/` por
defecto, o la que fije la variable `ESTILO_DECISIONES_DIR`.

## Antes de lanzarlo

El agente escribe en la carpeta del corpus (pasos 5 a 8). Si esta sesión no puede escribir ahí (un hook o
un permiso lo bloquea, como en sesiones remotas o desatendidas con permisos reducidos), no lo lances:
dile al usuario que corra `/estilo-global` desde una sesión con acceso.

## Cómo ejecutarlo

Lanza el subagente con el Agent tool (`subagent_type: "estilo-global"`). No necesita contexto de la
conversación: trabaja solo con archivos. Destila con el checklist `manage` (resumir, deduplicar,
priorizar, resolver conflictos), aplica RECONCILE (no borra patrones: marca `superado-por` y preserva la
trayectoria), y emite: `GLOBAL.md` (con refs de evidencia compactas), `GLOBAL-DIGEST.md` (el que se
inyecta, magro), y `GLOBAL-EVIDENCE.md` (mapa completo principio a episodios, para auditar). Cuando
termine:

1. Resume al usuario qué patrones se reforzaron o aparecieron, qué quedó `superado-por` (si hubo
   contradicciones), y confirma que los cuatro archivos quedaron coherentes.
2. Versionado: `GLOBAL.md` vive en la carpeta del corpus, fuera de los repos de proyecto, así que no se
   commitea con un proyecto. Si esa carpeta es un repo git, el paso 8 del agente ya commitea y pushea los
   cuatro archivos por ruta explícita; confirma en el resumen que ese commit se hizo (o por qué no).

## Cuándo usarlo

- Tras registrar varias sesiones nuevas con `/registrar-estilo` (sobre todo si hubo patrones nuevos).
- Antes de querer "exportar" el gemelo (pegar la síntesis como system prompt de otro agente).
- Periódicamente (p. ej. mensual) para mantener el perfil al día.
