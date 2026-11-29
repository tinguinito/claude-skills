#!/usr/bin/env node
/**
 * Traduce las marcas de una grabación (<nombre>-<perfil>-marcas.json, reloj del
 * sistema en ms) a segundos del video FINAL que entrega montar.sh.
 *
 * Uso (montar.sh lo llama solo cuando recibe --marcas):
 *   node linea-de-tiempo.mjs --marcas grabaciones/demo-escritorio-marcas.json \
 *     --video grabaciones/demo-escritorio.webm --out linea-de-tiempo.json \
 *     [--desde SEG] [--hasta SEG] [--speed 1.6] [--antes SEG]
 *
 *   --desde/--hasta  el mismo recorte en el tiempo que se le pasó a montar.sh
 *   --speed          la aceleración del montaje (por defecto, la velocidad del guion)
 *   --antes          segundos de placas que van antes del video (logo de intro y título)
 *
 * Referencia de tiempo: si la grabación trae marcador negro (config.sincronia), se
 * ubica con blackdetect y la precisión es de fotograma. Si no, se usa el instante en
 * que nació la página (t0), con un error de unos 0,3 s.
 *
 * Salida: { video, velocidad, sincronia, placas, marcas: [{ tipo, texto, inicio, fin }] }
 * con inicio y fin en segundos del video final, redondeados a centésimas. Las marcas
 * que quedan fuera del recorte se omiten; las que lo cruzan se acotan.
 */
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
const opt = (n, def) => { const i = args.indexOf('--' + n); return i >= 0 ? args[i + 1] : def; };

const archivoMarcas = opt('marcas');
const video = opt('video');
if (!archivoMarcas || !video) {
  console.error('Uso: node linea-de-tiempo.mjs --marcas M.json --video V.webm [--out L.json] [--desde S] [--hasta S] [--speed X] [--antes S]');
  process.exit(1);
}
const datos = JSON.parse(readFileSync(archivoMarcas, 'utf8'));
const desde = Number(opt('desde', 0)) || 0;
const hasta = opt('hasta') != null ? Number(opt('hasta')) : null;
const speed = Number(opt('speed', datos.velocidad ?? 1)) || 1;
const antes = Number(opt('antes', 0)) || 0;
const salida = opt('out', path.join(path.dirname(archivoMarcas), 'linea-de-tiempo.json'));

if (Math.abs(speed - (datos.velocidad ?? 1)) > 0.01) {
  console.error(`AVISO: el montaje va a ${speed}x y el guion calculó los rótulos para ${datos.velocidad ?? 1}x. ` +
    'Pon config.velocidad igual a --speed o los rótulos durarán otra cosa en pantalla.');
}

// Instante del reloj (ms) a segundo del .webm.
let aVideo = (ms) => (ms - datos.t0) / 1000;
let sincronia = 'aproximada (t0)';
const marcador = datos.marcas.find((m) => m.tipo === 'marcador');
if (marcador) {
  // blackdetect informa por stderr: se redirige a stdout para leerlo.
  const log = (() => {
    try {
      return execFileSync('sh', ['-c', 'ffmpeg -hide_banner -t 60 -i "$1" -vf "blackdetect=d=0.5:pix_th=0.10:pic_th=0.97" -an -f null - 2>&1', 'sh', video], { encoding: 'utf8' });
    } catch (e) { return String(e.stdout ?? ''); }
  })();
  const m = log.match(/black_start:([\d.]+)\s+black_end:([\d.]+)/);
  if (m) {
    // Se ancla al FIN del negro: el negro se quita justo después de tomar
    // marcador.fin, mientras que su inicio incluye el tiempo que tardó en pintarse.
    const finNegro = Number(m[2]);
    aVideo = (ms) => finNegro + (ms - marcador.fin) / 1000;
    sincronia = `marcador negro en ${m[1]} a ${m[2]} s del video`;
    if (desde < finNegro) {
      console.error(`AVISO: el negro de sincronía queda dentro del video final. Recorta con --desde ${Math.ceil(finNegro * 10) / 10} o más.`);
    }
  } else {
    console.error('AVISO: no se encontró el marcador negro; se usa t0 (error de unos 0,3 s).');
  }
}

// Segundo del .webm a segundo del video final.
const aFinal = (s) => antes + (s - desde) / speed;
const r2 = (x) => Math.round(x * 100) / 100;

const marcas = [];
for (const m of datos.marcas) {
  if (m.tipo === 'marcador') continue;
  let i = aVideo(m.inicio);
  let f = aVideo(m.fin ?? m.inicio);
  if (f <= desde || (hasta != null && i >= hasta)) continue;
  i = Math.max(i, desde);
  if (hasta != null) f = Math.min(f, hasta);
  marcas.push({ tipo: m.tipo, texto: m.texto, inicio: r2(aFinal(i)), fin: r2(aFinal(f)) });
}

const resultado = { video: datos.video, velocidad: speed, sincronia, placas: r2(antes), marcas };
writeFileSync(salida, JSON.stringify(resultado, null, 2));
console.log(salida);
