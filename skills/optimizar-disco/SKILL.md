---
name: optimizar-disco
description: Diagnostica qué ocupa el disco de un Mac y genera un script de limpieza auditable con las rutas concretas, para que el usuario lo ejecute donde quiera. Usar cuando pidan "se me está llenando el disco", "libera espacio", "optimiza el almacenamiento", "qué está ocupando tanto", "no me queda espacio", o cuando algo falle por falta de espacio.
---

# Optimizar el disco de un Mac

Herramienta: `diagnosticar-disco.py`, en la carpeta de esta skill (la que contiene este
`SKILL.md`; en los comandos de abajo, `$SKILL_DIR`). La ruta depende del asistente donde se
instaló, así que tómala de dónde leíste este archivo. Ver su `README.md` para el diseño y los
límites conocidos.

## El reparto de trabajo: tú diagnosticas, el usuario borra

El programa **nunca borra**: mide y emite un script de shell con las rutas literales. Tu trabajo es
correr el diagnóstico, interpretarlo, y entregarle el script. Tres razones:

1. Un borrado es irreversible y tú no sabes si esa carpeta de nombre opaco es el trabajo de la
   semana pasada.
2. Muchos repos tienen `Bash(rm -rf*)` en `deny` justamente para esto. **No lo esquives** con
   `find -delete`, `rm -r` sin `-f`, `unlink` ni un script intermedio: eludir el gate es peor que
   el problema que resuelve. Si te bloquea, dilo y entrega el comando.
3. El script generado es auditable línea por línea. Ese es el entregable, y su valor está en que
   una persona lo lea.

## Procedimiento

**1. Hora real y estado del disco.**

```bash
date '+%Y-%m-%d %H:%M:%S %Z'
df -h /System/Volumes/Data
```

**2. Diagnóstico y generación.** Tarda 2-3 minutos en un disco lleno, así que córrelo en background
y avisa que está corriendo:

```bash
python3 "$SKILL_DIR/diagnosticar-disco.py" \
  --generar ~/limpiar-disco-$(date +%Y%m%d).sh
```

Con `--json` obtienes la misma información estructurada, útil si vas a razonar sobre las cifras.

**3. Verifica los hallazgos grandes antes de recomendarlos.** El programa excluye solo las VMs, los
procesos vivos y los repos activos, pero no puede saber todo. Antes de decirle a alguien que borre
algo de varios GB, míralo:

- **¿Es un modelo de IA que sí ocupa?** Los de transcripción (Whisper, ASR) suelen alimentar
  herramientas propias del usuario. Pregunta, y agrégalo a `~/.optimizar-disco.conf` como
  `protegido:` para que no vuelva a aparecer nunca.
- **¿Es una carpeta de trabajo en curso?** Un nombre opaco en `Downloads` puede ser material de un
  cliente. Pregunta.
- **Antes de llamar "basura" a algo desconocido, búscalo:** un `grep -ril <término>` sobre sus repos
  cuesta segundos y evita hacerle explicar al usuario algo que ya está documentado en un repo.
- **Antes de proponer respaldar algo "sin copia", pregunta de dónde vino.** Un audio, una foto o un
  documento en Descargas puede ser una copia de algo que ya vive en iCloud (las notas de voz de
  Apple, las fotos), en el teléfono o en un correo. Proponer subirlo a otro lado es trabajo inútil
  y obliga al usuario a explicarlo. Si no hay forma de saberlo, pregunta antes de armar el respaldo.

**3b. Descargas, archivo por archivo.** Descargas acumula copias de cosas que ya existen en otro
lado. Para decidir sin adivinar:

1. Saca el MD5 de cada archivo de Descargas (`md5 -r ~/Downloads/*`).
2. Compáralo contra los repos y carpetas de trabajo del usuario (`find <raíz> -type f -size +100k
   -exec md5 -r {} +`) y, si tiene una nube montada o accesible, contra ella.
3. Lo que tiene un gemelo idéntico en otro lado va al script de limpieza, citando dónde está la
   copia. Lo que no existe en otro lado se le muestra al usuario para que decida: respaldar (y
   verificar el MD5 de la copia antes de borrar), conservar o borrar.
4. Los archivos con claves o credenciales sueltos en Descargas se señalan aparte, sin abrirlos.

**3c. Cuando `df` y el diagnóstico no cuadran.** Si el disco ocupado es mucho mayor que lo que
suma el diagnóstico, el espacio suele estar donde el programa no mira porque necesita permisos de
administrador. Revisa estos tres puntos y, si aplican, agrega los comandos **al script** (no los
ejecutes tú: los corre el usuario con `sudo`):

- **Carpetas de usuario huérfanas en `/Users`.** `ls -la /Users` y compáralo con las cuentas que
  existen (`dscl . -list /Users | grep -v '^_'`). Una carpeta de una cuenta borrada puede pesar
  decenas de GB (`sudo du -sh /Users/<carpeta>`). Confirma con el usuario antes de proponerla.
- **`macOS Install Data`.** Restos de una actualización del sistema en
  `/System/Volumes/Data/macOS Install Data` (`sudo du -sh` para medirla). Si no hay una
  actualización en curso, se puede borrar.
- **Índice de Spotlight sobredimensionado.** `sudo du -sh /System/Volumes/Data/.Spotlight-V100`.
  Si pesa varias decenas de GB, `sudo mdutil -E /` lo reconstruye desde cero (el sistema queda
  reindexando un rato y la búsqueda va lenta mientras tanto). Va al script, no se ejecuta desde la
  sesión.

**4. Reporta con cifras, no con adjetivos.** Un cuadro de qué ocupa cuánto, cuánto libera cada
bloque, y **qué no se va a tocar y por qué**. Esa última parte es la que genera confianza: muestra
que hubo verificación, no un borrado a ciegas.

**5. Entrega el script.** Copia el nombre del archivo desde el disco (`ls ~/limpiar-*.sh`), no lo
escribas de memoria: un nombre tipeado a mano ya se entregó mal una vez (un "projects" donde el
archivo decía "proyectos") y el usuario recibió un comando que no corría. En Claude Code:

```
! bash ~/limpiar-disco-AAAAMMDD.sh
```

Y dile que puede leerlo, editarlo, correrlo en su terminal o pegarlo en otra IA para que lo revise.
Es texto plano sin dependencias.

**6. Verifica el resultado contra el disco.** No confíes en lo que reportó el script: corre `df -h`
de nuevo y comprueba que lo que debía preservarse siga ahí.

## Errores que ya se cometieron (no los repitas)

- **No edites un script mientras corre, y compruébalo antes de tocarlo.** Bash lo lee por bloques
  guardando un offset de archivo; si cambia de longitud en caliente, el offset apunta a la mitad de
  otra línea y muere con un error de sintaxis en una línea que ya no existe. Pasó el 25/08/2026, y
  la advertencia escrita no bastó: se volvió a editar un script en caliente después. Antes de
  editar un script ya entregado:

  ```bash
  pgrep -fl '<nombre-del-script>.sh' || echo "no está corriendo"
  ```

  Si está corriendo, no lo toques: espera a que termine o escribe un script nuevo con otro nombre.
  Si no está corriendo, pregunta si ya se corrió (y mira su salida o `df`) antes de cambiarlo: un
  script que ya se ejecutó no se corrige, se reemplaza por uno nuevo.
- **No confundas "mover" con "liberar".** Mover archivos dentro del mismo volumen no libera un solo
  byte. Si el usuario quiere ordenar para pasar cosas a un disco externo, dilo explícito.
- **No reportes espacio liberado sin medirlo con `df`.** Un `du` sobre un directorio recién borrado
  reporta lo que el sistema ya recreó vacío.
- **Dos archivos del mismo tamaño no son el mismo archivo.** Compara fechas antes de llamar
  duplicado a algo: un `.rar` más nuevo que el `.mp4` no es su origen, es otra descarga.
- **Una carpeta de 18 GB puede ser lo más importante del disco.** Antes de proponerla, `ls` su
  contenido: `vmlinuz` + `rootfs.img` es una máquina virtual activa, no caché.

## Después de limpiar

Si la limpieza fue significativa, deja el resultado en la nota de sesión del proyecto: cuánto se
liberó, de qué, qué se preservó y por qué, y qué quedó disponible para la próxima vez. Así la
próxima sesión no re-deriva el desglose del disco desde cero.

Y cuando el usuario diga "eso no lo toques", agrégalo a `~/.optimizar-disco.conf`, no solo lo
recuerdes en la conversación: ahí sobrevive a la sesión.

## Herramientas para la persona usuaria (doble clic, sin terminal)

En `herramientas/` hay dos archivos `.command` pensados para dejarlos en el Escritorio de quien
usa el Mac. Se ejecutan con doble clic y hablan en lenguaje simple. Ninguno borra de forma
permanente: uno solo mueve archivos y el otro manda a la Papelera lo que la persona marca.

- **`Ordenar Descargas por fecha y tipo.command`**: mueve lo suelto de Descargas a carpetas por
  fecha de descarga (los últimos 3 meses uno por uno, y lo anterior por tramos de antigüedad) y,
  dentro de cada fecha, por tipo (Documentos, Planillas, Imágenes, Videos y audio, Instaladores y
  comprimidos, Carpetas, Otros). No renombra ni borra. Deja un registro en
  `~/Library/Logs/OrdenarDescargas/` y se deshace con `--deshacer`.
- **`Revisar archivos antiguos de Documentos.command`**: arma un reporte HTML de los archivos sin
  modificar hace más de 2 años (más pesados primero, resumen por año y por carpeta), y si la
  persona quiere, le muestra una lista para marcar cuáles mandar a la Papelera, con confirmación.
  Excluye la carpeta `Personal y trámites` y no abre el contenido de ningún archivo.

Cómo entregarlos: cópialos al Escritorio con permiso de ejecución (`chmod +x`). La primera vez
macOS puede pedir permiso a Terminal para acceder a Descargas, Documentos o controlar Finder.
Probados con carpetas sintéticas; los diálogos y el envío a la Papelera usan AppleScript y
conviene probarlos una vez con la persona delante.
