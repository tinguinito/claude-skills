---
name: grabar-demo
description: Graba videos de demo de cualquier proyecto (web) con Playwright y los deja listos para enviar a un cliente o publicar en redes. El recorrido queda en código, así que se regraba idéntico cuando la app cambia. Incluye montaje con ffmpeg (recorte del marco del navegador, logos de entrada y cierre, aceleración) y musicalización con verificación previa de la pista. Usar cuando pidan "graba un demo", "video de la plataforma", "un extracto para redes", "el dulce para el cliente", o /grabar-demo.
---

# Grabar demos de producto

Convierte cualquier app web en un video de demo reproducible. Sirve para adjuntar a una
propuesta, para pedir una reunión de cierre y como material de redes.

**Principio:** el recorrido se escribe como código (un *guion* de Playwright que vive en el
repo del proyecto). Cuando la app cambia, se vuelve a correr y el video sale igual, sin
volver a grabar a mano.

## Flujo

1. **Guion:** copiar `scripts/guion.ejemplo.mjs` a `<repo-del-proyecto>/demos/<nombre>.mjs`
   y escribir el recorrido con las utilidades de abajo. Antes de escribirlo, armar el relato
   (regla 5): qué dice la placa inicial y qué dice cada caption.
2. **Grabar:** `node <skill>/scripts/grabar.mjs demos/<nombre>.mjs --salida grabaciones`
   Deja un `.webm` del tamaño exacto del viewport y un `-marcas.json` con los tiempos de
   cada escena y rótulo.
3. **Montar:** `scripts/montar.sh` agrega logos, placa de título, fundidos y aceleración, y
   entrega `.mp4`.
4. **Música:** `scripts/verificar-audio.sh` sobre la pista, y recién después
   `scripts/musicalizar.sh`.
5. **Entregar:** mandar el archivo por `SendUserFile` **y** decir en el chat qué muestra,
   cuánto dura y en qué formato quedó.

## Reglas que no se saltan

**1. Nunca se ve el marco del navegador.** Ni bordes de ventana, ni pestañas, ni barra de
URL. Si aparece `localhost:5173`, el video comunica "esto corre en el notebook de alguien",
no "esto es un producto". Grabando con `grabar.mjs` el problema no existe: Playwright captura
solo el viewport. Si por alguna razón el material viene de una captura de pantalla del
sistema, es **obligatorio** recortar con `--crop W:H:X:Y`, y verificar el recorte extrayendo
un frame antes de montar el video completo:
`ffmpeg -ss 5 -i entrada.mov -vf "crop=W:H:X:Y" -frames:v 1 check.png`

**2. La pista musical se verifica antes de usarla.** Correr `verificar-audio.sh <pista>`
siempre, aunque suene instrumental. En un caso real la pista candidata venía de un video de
otro cliente: si hubiera traído locución, el demo habría nombrado a la empresa equivocada. Una
transcripción que devuelve frases inconexas o los típicos "Subtítulos por..." indica audio
sin voz; texto coherente y repetido indica que hay locución y la pista se descarta.
Si el video va a **redes**, confirmar además la **licencia** de la pista: una pista reutilizada
de otro material propio no equivale a una licencia para publicar.

**3. El audio original de la app no va.** `montar.sh` descarta la pista de audio de entrada
(`-an`). Si hace falta locución, se graba aparte y se monta explícitamente.

**4. Verificar el resultado antes de entregarlo.** Extraer 3 o 4 frames del `.mp4` final y
mirarlos (`ffmpeg -ss N -i final.mp4 -frames:v 1 f.jpg`). Un video que sale con franjas,
proporción rara o el logo cortado se detecta en 20 segundos y no después, en el correo del
cliente. Ojo: un frame que se ve "con franjas" en una vista previa a veces es solo el visor;
comparar contra las dimensiones reales (`ffprobe`).

**5. Un demo para cliente o redes cuenta una historia.** Abre con una placa que dice de qué
se trata (`--titulo` de `montar.sh`) y lleva captions continuos, como si alguien relatara lo
que pasa en pantalla: qué problema se resuelve, qué hace la persona, qué gana. Un recorrido
con cortes secos y un rótulo suelto por escena se siente como una grabación de prueba, no
como un producto, y obliga a rehacer el video. Antes de grabar, escribir el relato completo
(placa y captions en orden) y recién después el guion que lo ilustra. Si el demo tiene
secciones, cada una abre con su propia placa o con `u.escena(...)`.

## Utilidades del guion

El guion recibe `(page, u)`. `page` es la página de Playwright; `u` agrega ritmo de demo:

| Utilidad | Para qué |
|---|---|
| `u.pausa(ms)` | dar tiempo de lectura |
| `u.mover(selector \| {x,y})` | mover el cursor visible en curva suave |
| `u.click(selector)` | mover, pulsar con destello y hacer clic |
| `u.escribir(selector, texto)` | tecleo con ritmo humano |
| `u.scroll(px \| selector)` | scroll suave |
| `u.esperar(selector)` | esperar a que algo aparezca |
| `u.rotulo(texto, { posicion })` | caption transitorio que explica el paso puntual. Abajo por defecto; `posicion: 'superior'` lo sube cuando tapa el remate de la pantalla o una barra fija de la app |
| `u.escena(texto \| null)` | título de escena, FIJO arriba, hasta el próximo `u.escena(...)` |
| `u.ocultarTexto('aviso', …)` | esconder banners del entorno de prueba |
| `u.css(reglas)` | inyectar CSS en la página |

El cursor no existe en una grabación de Playwright, por eso se dibuja uno: sin él, el video
muestra cosas que cambian sin causa visible.

**`rotulo` vs `escena`.** Un demo con más de un caso (p. ej. "cambio el mismo día" vs "cambio
al día siguiente") necesita dos capas de texto, no una sola:
- `u.rotulo(texto)` es el **paso puntual** ("se busca el producto de reemplazo"). Desaparece solo.
  Su duración se calcula por tiempo de lectura **en el video final**: ~420 ms por palabra, piso
  2,6 s y techo 6 s, multiplicado por `config.velocidad`. Ese valor tiene que ser el mismo
  `--speed` que se le pasa a `montar.sh`: si el guion dice 1 y el montaje acelera a 1,6x, un
  rótulo de 2,6 s queda en 1,6 s de pantalla y no se alcanza a leer (es el caso de los
  captions "que desaparecen muy rápido"). Para que se lean mejor se alarga el rótulo, no se
  baja la velocidad del video. No pases `ms` a mano salvo que quieras forzar una duración en
  crudo (no se multiplica por la velocidad).
- `u.escena(texto)` es el **título del caso/escenario que está corriendo** ("Caso B: el cambio se
  procesa al día siguiente"). Queda fijo arriba, sin desaparecer, hasta el siguiente `u.escena(...)`
  (o `u.escena(null)` para quitarlo al final). Úsalo al empezar cada escenario distinto del demo,
  para que quien lo mira nunca pierda de vista "qué estoy viendo ahora" aunque los `rotulo`
  puntuales ya se hayan borrado.

Regla práctica: si el guion tiene un solo recorrido lineal, `escena` es opcional. Si tiene **dos o
más casos/escenarios** que se comparan (el patrón más común cuando el demo explica un fix de bug:
"así se veía el problema" vs "así queda corregido", o "mismo turno" vs "turno distinto"), usa
`escena` para titular cada uno y no dependas solo de los `rotulo` transitorios.

## Comandos

```bash
SKILL=<carpeta de esta skill>   # donde la dejó instalar.sh

# Grabar (escritorio y móvil son dos pasadas del mismo guion)
node $SKILL/scripts/grabar.mjs demos/panel.mjs --salida grabaciones
node $SKILL/scripts/grabar.mjs demos/panel.mjs --salida grabaciones --perfil movil
#   --headed  para verlo correr mientras se ajusta el guion

# Montar: logo del cliente, placa de título, el logo propio al cierre, 1,6x
$SKILL/scripts/montar.sh --in grabaciones/panel-escritorio.webm --out demo-escritorio.mp4 \
  --speed 1.6 --logo-intro assets/logo-cliente.png --titulo 'Panel de operaciones\nen tiempo real' \
  --marcas grabaciones/panel-escritorio-marcas.json

# Música (verificar primero)
$SKILL/scripts/verificar-audio.sh musica.m4a
$SKILL/scripts/musicalizar.sh demo-escritorio.mp4 demo-final.mp4 musica.m4a 0.32
```

Opciones de `montar.sh`:

| Opción | Para qué |
|---|---|
| `--speed X` | aceleración; debe coincidir con `config.velocidad` del guion |
| `--desde SEG` / `--hasta SEG` | recorte en el tiempo de la grabación |
| `--crop W:H:X:Y` | recorte de imagen (obligatorio si el material viene de captura de pantalla) |
| `--logo-intro RUTA` / `--ancho-intro PX` | logo del cliente al inicio |
| `--logo-cierre RUTA` / `--ancho-cierre PX` / `--sin-cierre` | logo de cierre (por defecto `assets/logo-cierre.png`) |
| `--dur-logo SEG` | duración de cada placa de logo (2,6) |
| `--titulo TEXTO` | placa de título antes del video; `\n` fuerza un salto de línea |
| `--dur-titulo SEG` | duración de la placa de título (2,6) |
| `--titulo-tam PX` | tamaño del texto del título (62) |
| `--titulo-color COLOR` | color del texto del título (`#222222`) |
| `--fuente RUTA` | fuente `.ttf`/`.otf`/`.ttc` del título (por defecto, una del sistema) |
| `--fondo COLOR` | fondo de las placas (`white`) |
| `--marcas JSON` | escribe `linea-de-tiempo.json` junto al `.mp4` (ver abajo) |
| `--fps N` | cuadros por segundo (50) |

`--desde` es el que más se usa: casi todo guion empieza con un login o una carga que no
debe salir en el video. Se graba completo y se recorta en el montaje.

## Marcas y línea de tiempo (locución o subtítulos)

`grabar.mjs` deja junto al `.webm` un `<nombre>-<perfil>-marcas.json` con el inicio y el fin
de cada `u.escena` y cada `u.rotulo`. Con `--marcas`, `montar.sh` lo traduce a
`linea-de-tiempo.json`: las mismas marcas en segundos **del video final**, ya descontados el
recorte, la aceleración y las placas de entrada. Sirve para montar una locución encima o
generar subtítulos sin medir a ojo.

Sin más, la referencia es el instante en que nace la página (error de unos 0,3 s). Para
precisión de fotograma, `config.sincronia: true` pinta 1,2 s de negro al empezar; el montaje
lo ubica con `blackdetect` y avisa con qué `--desde` dejarlo fuera del video.

## Región y marca

- **Región:** el grabador usa por defecto `locale: 'es-CL'` y `timezone: 'America/Santiago'`
  (fechas, números y hora). Se cambian en el `config` del guion. Chromium se lanza además
  con `--lang` igual al locale: sin eso, los `<input type="date">` salen en formato de EE. UU.
  aunque el contexto esté en otro idioma.
- **Marca:** por defecto todo es neutro (cursor y escena gris oscuro, fuente del sistema,
  título `#222222`). La identidad propia vive fuera de git, en `assets/` (igual que los
  logos):
  - `assets/marca.json` para el grabador: `{ "color": "#1F2937", "acento": "#60A5FA", "fuente": "Inter" }`
    (`color` pinta cursor y escena, `acento` el pulso del clic, `fuente` el texto en pantalla;
    `config.marca` en el guion manda sobre el archivo).
  - `assets/marca.conf` para el montaje, en sintaxis de bash: `COLOR_TIT="#1F2937"`,
    `FUENTE="$HOME/Library/Fonts/MiFuente-SemiBold.ttf"`, `FONDO="white"`. Las opciones de la
    línea de comandos mandan sobre él.

## Cuando la app necesita servicios locales

Un demo de una app con backend necesita el entorno arriba, y ahí aparecen dos problemas que
la skill ya resuelve:

- **Puertos ocupados por otro proyecto.** `config.redirigir = { 'localhost:9099':
  '127.0.0.1:9098' }` manda las llamadas de la página a otro puerto. Sirvió para levantar un
  emulador de Firebase propio cuando otro proyecto tenía tomado el habitual, sin tocar la
  sesión ajena. Vale para cualquier servicio, no solo Firebase.
- **Datos de prueba que ensucian la pantalla.** Productos "QA", categorías "test", avisos de
  suscripción vencida. Lo cosmético (banners de estado del entorno) se tapa con
  `u.ocultarTexto()`; lo que es basura en los datos conviene limpiarlo en la base de
  desarrollo antes de grabar, no maquillarlo. Regla: **maquillar el entorno sí, maquillar el
  producto no**: si el video muestra algo que la app no hace, deja de ser un demo.

Y avisa siempre a quien va a usar el video de qué se ocultó: es información que él necesita
para responder cuando el cliente pregunte.

## Escritorio y móvil

**Si grabas en móvil y sale el layout de escritorio, a la página le falta el meta viewport.**
Sin `<meta name="viewport" content="width=device-width, initial-scale=1">`, el navegador usa un
viewport virtual de ~980 px e ignora las media queries, aunque el video mida 500 px de ancho. El
resultado es un demo "móvil" con la tabla completa y la letra minúscula. Se detecta mirando un
frame; se arregla en la página, no en el guion.

`--perfil movil` en la línea de comandos manda sobre el `viewport` del guion, así que el
mismo archivo se graba en los dos formatos. Lo que **no** se traslada solo es el recorrido:
un layout móvil esconde el menú lateral y los selectores del guion de escritorio dejan de
tener caja visible (el grabador falla con "No se encontró el elemento…" y guarda igual lo
grabado hasta ahí). Para móvil conviene un guion propio, corto, con los selectores de la
barra inferior.

## Formatos

- **Escritorio / correo a cliente:** viewport 1600×1000 (o el del mock), 1,5x a 1,7x de
  velocidad, entre 1 y 2 minutos. Más largo que eso no se ve completo.
- **Móvil / redes:** perfil `movil` (500×990, vertical), 15 a 30 segundos, un solo mensaje.
- Salida siempre H.264 `yuv420p` con `+faststart`: reproduce en cualquier cliente de correo
  y en el teléfono.

## Requisitos

Node 20 o superior, `npm install` y `npx playwright install chromium` en la carpeta de la
skill, `ffmpeg` y, para la verificación de audio, `whisper-cli` con el modelo en `~/.cache/whisper-models/`
(configurable con `WHISPER_MODELO`).

## Precedente

Primer uso real: dos videos del mock de una plataforma enviados a un cliente (escritorio
1552×992 a 1,6x, y móvil 500×990 de 18 s). Ahí se aprendieron las dos reglas duras de arriba:
recortar el marco del navegador y verificar la pista antes de usarla. La regla del relato y
el cálculo de los rótulos sobre el video acelerado vinieron después, de demos que hubo que
rehacer porque los captions pasaban demasiado rápido y el inicio se sentía seco.
