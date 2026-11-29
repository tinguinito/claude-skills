# Instalar la skill `grabar-demo`

Graba videos de demo de cualquier app web con Playwright y los deja listos para enviar a un
cliente o publicar en redes. El recorrido queda escrito como código, así que se regraba
idéntico cuando la app cambia.

## Requisitos

- **Node 20 o superior** (`node -v`)
- **ffmpeg**: `brew install ffmpeg` en Mac, `apt install ffmpeg` en Linux
- Opcional, solo para verificar la música: **whisper.cpp** (`brew install whisper-cpp`) con un
  modelo en `~/.cache/whisper-models/` (por defecto busca `ggml-large-v3-turbo-q5_0.bin`; se
  puede apuntar a otro con la variable `WHISPER_MODELO`)

## Instalación

La skill se instala con el `instalar.sh` de la raíz del repo, que la enlaza en los asistentes
que encuentre en la máquina (Claude Code, Copilot CLI, Gemini CLI, Codex CLI y los
compatibles con el formato antigravity):

```bash
git clone <url-del-repo> claude-skills
cd claude-skills
bash instalar.sh            # detecta los asistentes, pregunta y crea los symlinks

# Playwright y su navegador, dentro de la carpeta de la skill
cd skills/grabar-demo
npm install
npx playwright install chromium
```

Con symlinks (lo normal), editar la skill en el repo la actualiza en todos los asistentes.
`bash instalar.sh --copiar` deja una copia independiente, que hay que reinstalar después de
cada `git pull`. `bash instalar.sh --verificar` muestra el estado sin tocar nada.

En la próxima sesión del asistente aparece como `/grabar-demo`, y también se puede usar a mano
con los scripts.

## Probar que quedó bien

```bash
SKILL="$PWD"   # la carpeta skills/grabar-demo del repo
cd "$(mktemp -d)"
cat > prueba.mjs <<'EOF'
export const config = { nombre: 'prueba', url: 'https://example.com', perfil: 'escritorio' };
export default async function guion(page, u) {
  await u.rotulo('Funciona');
  await u.scroll(300);
}
EOF
node "$SKILL/scripts/grabar.mjs" prueba.mjs --salida grabaciones
"$SKILL/scripts/montar.sh" --in grabaciones/prueba-escritorio.webm --out prueba.mp4 --titulo 'Prueba'
open prueba.mp4   # en Linux: xdg-open prueba.mp4
```

Si el archivo se reproduce, abre con la placa "Prueba" y termina con el logo de cierre (si
pusiste uno en `assets/`), está todo en su lugar.

## Cómo se usa en el día a día

1. Se escribe un guion en el repo del proyecto (`demos/<nombre>.mjs`), copiando
   `scripts/guion.ejemplo.mjs`.
2. Se graba: `node <carpeta de la skill>/scripts/grabar.mjs demos/<nombre>.mjs --salida grabaciones`
3. Se monta con `scripts/montar.sh` (placa de título, logos, recorte, velocidad).
4. Si lleva música, se verifica la pista con `scripts/verificar-audio.sh` **antes** de
   montarla con `scripts/musicalizar.sh`.

El detalle completo, las utilidades del guion y las reglas del formato están en `SKILL.md`.

## Dos reglas que no conviene saltarse

1. **Nunca se ve el marco del navegador.** Grabando con `grabar.mjs` no puede pasar, porque
   Playwright captura solo el viewport. Si el material viene de una captura de pantalla del
   sistema, hay que recortar con `--crop`: una barra de URL con `localhost` en el video le
   dice al cliente que está viendo algo corriendo en el notebook de alguien.
2. **La pista musical se verifica antes de usarla**, aunque suene instrumental. Una pista
   sacada de otro video puede traer locución nombrando a otro cliente. Y si el video va a
   redes, hay que confirmar además la licencia.

## Personalizar la marca

Por defecto la skill es neutra: cursor y título de escena en gris oscuro, fuente del sistema
y título de placa en `#222222`. Tu identidad va en la carpeta `assets/`, que no se publica en
git:

- `assets/logo-cierre.png`: el logo de la placa final. También se puede pasar en cada
  montaje con `--logo-cierre /ruta/al/logo.png`, o quitar con `--sin-cierre`.
- `assets/marca.json`: colores y fuente de lo que dibuja el grabador, por ejemplo
  `{ "color": "#1F2937", "acento": "#60A5FA", "fuente": "Inter" }`.
- `assets/marca.conf`: color y fuente de la placa de título, en sintaxis de bash, por
  ejemplo `COLOR_TIT="#1F2937"` y `FUENTE="$HOME/Library/Fonts/MiFuente-SemiBold.ttf"`.
