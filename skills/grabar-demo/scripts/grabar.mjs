#!/usr/bin/env node
/**
 * Grabador de demos con Playwright.
 *
 * Uso:  node grabar.mjs <guion.mjs> [--salida DIR] [--perfil escritorio|movil] [--headed]
 *
 * El guion es un módulo ES que exporta:
 *   export const config = { nombre, url, perfil?, viewport?, escala?, velocidad?,
 *                           locale?, timezone?, tema?, sincronia?, marca?, redirigir? }
 *   export default async function guion(page, u) { ... }
 *
 * Además del .webm deja <nombre>-<perfil>-marcas.json con el inicio y el fin de cada
 * escena y rótulo (reloj del sistema, ms). `montar.sh --marcas` lo traduce a
 * segundos del video final (linea-de-tiempo.json), que sirve para montar una
 * locución o subtítulos encima.
 *
 * Playwright graba SOLO el viewport: no hay marco de ventana ni barra de URL en el
 * archivo resultante, así que el "localhost:5173" nunca aparece. Esa es la razón
 * principal de grabar así y no con captura de pantalla del sistema.
 */
import { chromium } from 'playwright';
import { pathToFileURL } from 'node:url';
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const args = process.argv.slice(2);
if (!args[0]) { console.error('Falta el guion. Uso: node grabar.mjs <guion.mjs> [--salida DIR] [--perfil escritorio|movil] [--headed]'); process.exit(1); }

const guionPath = path.resolve(args[0]);
const opt = (n, def) => { const i = args.indexOf('--' + n); return i >= 0 ? args[i + 1] : def; };
const salida = path.resolve(opt('salida', path.join(process.cwd(), 'grabaciones')));
const headed = args.includes('--headed');

const PERFILES = {
  escritorio: { width: 1600, height: 1000 },
  movil: { width: 500, height: 990 },
};

const mod = await import(pathToFileURL(guionPath).href);
const config = mod.config ?? {};
const guion = mod.default;
if (typeof guion !== 'function') { console.error('El guion debe exportar por defecto una función async (page, u).'); process.exit(1); }

const perfilCLI = args.includes('--perfil');
const perfil = opt('perfil', config.perfil ?? 'escritorio');
// Un --perfil explícito en la línea de comandos manda sobre el viewport del guion:
// así el mismo guion se graba en escritorio y en móvil sin editarlo.
const viewport = (perfilCLI ? PERFILES[perfil] : config.viewport ?? PERFILES[perfil]) ?? PERFILES.escritorio;
const nombre = config.nombre ?? path.basename(guionPath, '.mjs');

// Velocidad del montaje final (el --speed de montar.sh). Los rótulos calculan su
// duración para el video YA acelerado: con 1,6x, un rótulo de 2,6 s en crudo dura
// 1,6 s en pantalla y no se alcanza a leer. Tiene que coincidir con --speed.
const velocidad = Number(config.velocidad ?? 1) || 1;

// Valores regionales por defecto (español de Chile). Se cambian en el guion con
// config.locale y config.timezone.
const locale = config.locale ?? 'es-CL';
const timezone = config.timezone ?? 'America/Santiago';

// Identidad visual de lo que dibuja el grabador (cursor, rótulo, escena). Por
// defecto es neutra. Una marca propia va en assets/marca.json (fuera de git, como
// los logos) o en config.marca del guion, que manda sobre el archivo:
//   { "color": "#1F2937", "acento": "#60A5FA", "fuente": "Inter" }
const AQUI = path.dirname(fileURLToPath(import.meta.url));
let marcaLocal = {};
const archivoMarca = path.join(AQUI, '..', 'assets', 'marca.json');
if (existsSync(archivoMarca)) {
  try { marcaLocal = JSON.parse(readFileSync(archivoMarca, 'utf8')); }
  catch (e) { console.error(`assets/marca.json no es JSON válido (${e.message}); se usa la marca neutra.`); }
}
const marca = { color: '#1F2937', acento: '#60A5FA', fuente: 'system-ui', ...marcaLocal, ...(config.marca ?? {}) };
const rgba = (hex, a) => {
  const h = String(hex).replace('#', '');
  const n = parseInt(h.length === 3 ? h.split('').map((c) => c + c).join('') : h, 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
};
const pinturas = {
  cursor: rgba(marca.color, 0.28), borde: rgba(marca.color, 0.85),
  pulso: rgba(marca.acento, 0.45), escena: rgba(marca.color, 0.92),
  fuente: `${marca.fuente},system-ui,sans-serif`,
};

mkdirSync(salida, { recursive: true });

// --lang hace falta además del locale del contexto: sin él, Chromium dibuja los
// <input type="date"> en formato de EE. UU. (10/21/2026) aunque el locale sea es-CL.
const browser = await chromium.launch({ headless: !headed, args: [`--lang=${locale}`] });
const context = await browser.newContext({
  viewport,
  deviceScaleFactor: config.escala ?? 2,
  isMobile: perfil === 'movil',
  hasTouch: perfil === 'movil',
  locale,
  timezoneId: timezone,
  colorScheme: config.tema ?? 'light',
  recordVideo: { dir: salida, size: viewport },
});

const page = await context.newPage();

// Marcas de tiempo (reloj del sistema, ms). `t0` es cuando nace la página, que es
// cuando Playwright empieza a grabar: sirve de referencia aproximada (unos 0,3 s de
// error). Para precisión de fotograma, config.sincronia pinta un marcador negro al
// inicio que montar.sh ubica con blackdetect (y que después se recorta con --desde).
const marcas = [];
const t0 = Date.now();
let escenaAbierta = null;

// Redirección de hosts (config.redirigir = { 'localhost:9099': '127.0.0.1:9098' }).
// Sirve cuando un servicio local del proyecto (por ejemplo un emulador de Firebase)
// está en otro puerto porque el habitual lo ocupa otra sesión de trabajo.
for (const [desde, hacia] of Object.entries(config.redirigir ?? {})) {
  await page.route(`**://${desde}/**`, async (ruta) => {
    const req = ruta.request();
    const destino = req.url().replace(desde, hacia);
    const r = await page.request.fetch(destino, {
      method: req.method(), headers: req.headers(), data: req.postData() ?? undefined,
    });
    await ruta.fulfill({ response: r });
  });
}

// Cursor visible: sin esto el video muestra cambios sin causa aparente.
await page.addInitScript((p) => {
  const pintar = () => {
    if (document.getElementById('__cursor_demo')) return;
    const c = document.createElement('div');
    c.id = '__cursor_demo';
    c.style.cssText = [
      'position:fixed', 'left:0', 'top:0', 'width:22px', 'height:22px',
      'border-radius:50%', `background:${p.cursor}`,
      `border:2px solid ${p.borde}`, 'box-shadow:0 2px 8px rgba(0,0,0,.25)',
      'pointer-events:none', 'z-index:2147483647',
      'transform:translate(-50%,-50%)', 'transition:width .12s,height .12s,background .12s',
    ].join(';');
    document.documentElement.appendChild(c);
    window.__moverCursor = (x, y) => { c.style.left = x + 'px'; c.style.top = y + 'px'; };
    window.__pulsoCursor = () => {
      c.style.width = '34px'; c.style.height = '34px'; c.style.background = p.pulso;
      setTimeout(() => { c.style.width = '22px'; c.style.height = '22px'; c.style.background = p.cursor; }, 180);
    };
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', pintar);
  else pintar();
  window.addEventListener('load', pintar);
}, pinturas);

let pos = { x: viewport.width / 2, y: viewport.height / 2 };
const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

/** Utilidades del guion. Todo es lento a propósito: un demo legible, no un test. */
const u = {
  page,
  viewport,
  perfil,
  /** Pausa explícita, en ms. Úsala para dar tiempo de lectura. */
  pausa: dormir,
  /** Mueve el cursor en curva suave hasta un punto o selector. */
  async mover(destino, pasos = 22) {
    const p = await puntoDe(destino);
    for (let i = 1; i <= pasos; i++) {
      const t = i / pasos;
      const e = t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t; // easeInOut
      const x = pos.x + (p.x - pos.x) * e;
      const y = pos.y + (p.y - pos.y) * e;
      await page.mouse.move(x, y);
      await page.evaluate(([x, y]) => window.__moverCursor?.(x, y), [x, y]).catch(() => {});
      await dormir(14);
    }
    pos = p;
  },
  /** Mueve el cursor hasta el elemento y hace clic con pulso visible. */
  async click(selector, { espera = 700 } = {}) {
    await page.locator(selector).first().scrollIntoViewIfNeeded().catch(() => {});
    await u.mover(selector);
    await page.evaluate(() => window.__pulsoCursor?.()).catch(() => {});
    await page.locator(selector).first().click();
    await dormir(espera);
  },
  /** Escribe con ritmo humano. */
  async escribir(selector, texto, { delay = 85, espera = 500 } = {}) {
    await u.mover(selector);
    await page.locator(selector).first().click();
    await page.locator(selector).first().pressSequentially(texto, { delay });
    await dormir(espera);
  },
  /** Scroll suave de N píxeles (o hasta un selector). */
  async scroll(cantidad, { duracion = 900 } = {}) {
    if (typeof cantidad === 'string') {
      await page.locator(cantidad).first().scrollIntoViewIfNeeded();
      await dormir(duracion);
      return;
    }
    const pasos = Math.max(8, Math.round(duracion / 40));
    for (let i = 0; i < pasos; i++) {
      await page.mouse.wheel(0, cantidad / pasos);
      await dormir(duracion / pasos);
    }
  },
  /** Espera a que un selector esté visible antes de seguir. */
  async esperar(selector, { timeout = 15000 } = {}) {
    await page.locator(selector).first().waitFor({ state: 'visible', timeout });
  },
  /** Inyecta CSS en la página (persiste mientras no haya recarga completa). */
  async css(reglas) {
    await page.addStyleTag({ content: reglas });
  },
  /**
   * Oculta de forma permanente cualquier elemento que contenga un texto.
   * Para banners de estado de los datos de prueba (avisos de suscripción,
   * bandas de entorno) que no son parte del producto que se quiere mostrar.
   */
  async ocultarTexto(...textos) {
    await page.evaluate((textos) => {
      const ocultar = () => {
        for (const t of textos) {
          // El nodo más profundo que contiene el texto: subir a un ancestro
          // grande esconde media pantalla (pasó con la barra de búsqueda).
          const candidatos = [...document.querySelectorAll('div,section,header,aside,p,span')]
            .filter((el) => el.textContent?.includes(t))
            .filter((el) => ![...el.children].some((h) => h.textContent?.includes(t)));
          for (const el of candidatos) {
            // Sube un solo nivel si el padre es la banda que envuelve al texto
            // (mismo texto, pocos hijos): así se va también el botón de al lado.
            const padre = el.parentElement;
            const caja = padre && padre.children.length <= 3 && padre !== document.body ? padre : el;
            caja.style.display = 'none';
          }
        }
      };
      ocultar();
      window.__ocultarDemo && clearInterval(window.__ocultarDemo);
      window.__ocultarDemo = setInterval(ocultar, 400);
    }, textos);
    await new Promise((r) => setTimeout(r, 300));
  },
  /**
   * Rótulo sobreimpreso para nombrar lo que se está mostrando.
   *
   * La duración por defecto se calcula por tiempo de lectura EN EL VIDEO FINAL:
   * ~420 ms por palabra, piso 2600 ms y techo 6000 ms (un caption no debe
   * eternizarse si el guion se equivocó de texto), multiplicado por
   * config.velocidad para que la aceleración del montaje no lo deje ilegible.
   * `ms` fuerza una duración en crudo y no se multiplica.
   *
   * `posicion`: 'inferior' (por defecto) o 'superior'. Súbelo cuando tape el remate
   * de la pantalla o una barra fija de la app.
   */
  async rotulo(texto, { ms, posicion = 'inferior' } = {}) {
    const palabras = texto.trim().split(/\s+/).filter(Boolean).length;
    const duracion = ms ?? Math.round(Math.min(6000, Math.max(2600, palabras * 420)) * velocidad);
    await page.evaluate(([texto, posicion, fuente]) => {
      const d = document.createElement('div');
      d.className = '__rotulo_demo';
      const abajo = posicion !== 'superior';
      d.style.cssText = [
        'position:fixed', 'left:50%', abajo ? 'bottom:42px' : 'top:42px', 'transform:translateX(-50%)',
        'background:rgba(20,20,24,.88)', 'color:#fff', 'padding:12px 22px', 'border-radius:10px',
        `font:600 17px/1.35 ${fuente}`, 'letter-spacing:.2px',
        'max-width:78%', 'text-align:center', 'z-index:2147483646',
        'opacity:0', 'transition:opacity .35s', 'pointer-events:none',
        'box-shadow:0 8px 28px rgba(0,0,0,.3)',
      ].join(';');
      d.textContent = texto;
      document.documentElement.appendChild(d);
      requestAnimationFrame(() => { d.style.opacity = '1'; });
    }, [texto, posicion, pinturas.fuente]);
    const marca = { tipo: 'rotulo', texto, posicion, inicio: Date.now(), fin: null };
    marcas.push(marca);
    await dormir(duracion);
    marca.fin = Date.now();
    await page.evaluate(() => {
      document.querySelectorAll('.__rotulo_demo').forEach((d) => {
        d.style.opacity = '0';
        setTimeout(() => d.remove(), 400);
      });
    });
    await dormir(420);
  },
  /**
   * Título de escena: a diferencia de `rotulo` (transitorio), este banner
   * queda FIJO en pantalla (arriba, discreto) hasta el próximo `u.escena(...)`
   * o `u.escena(null)` para quitarlo. Sirve para responder en todo momento
   * "¿qué estoy viendo?" cuando el demo tiene más de un escenario (ej. "Caso
   * A: cambio el mismo día" vs "Caso B: cambio al día siguiente"). Un `rotulo`
   * puntual no alcanza porque desaparece antes de que termine la escena completa.
   */
  async escena(texto) {
    if (escenaAbierta) escenaAbierta.fin = Date.now();
    escenaAbierta = texto ? { tipo: 'escena', texto, inicio: Date.now(), fin: null } : null;
    if (escenaAbierta) marcas.push(escenaAbierta);
    await page.evaluate(([texto, fondo, fuente]) => {
      document.querySelectorAll('.__escena_demo').forEach((d) => d.remove());
      if (!texto) return;
      const d = document.createElement('div');
      d.className = '__escena_demo';
      d.style.cssText = [
        'position:fixed', 'left:20px', 'top:20px',
        `background:${fondo}`, 'color:#fff', 'padding:8px 16px', 'border-radius:8px',
        `font:700 14px/1.3 ${fuente}`, 'letter-spacing:.3px',
        'text-transform:uppercase', 'max-width:60%', 'z-index:2147483645',
        'opacity:0', 'transition:opacity .35s', 'pointer-events:none',
        'box-shadow:0 6px 18px rgba(0,0,0,.28)',
      ].join(';');
      d.textContent = texto;
      document.documentElement.appendChild(d);
      requestAnimationFrame(() => { d.style.opacity = '1'; });
    }, [texto, pinturas.escena, pinturas.fuente]);
    await dormir(300);
  },
};

async function puntoDe(destino) {
  if (typeof destino === 'object' && destino && 'x' in destino) return destino;
  const caja = await page.locator(destino).first().boundingBox();
  if (!caja) throw new Error(`No se encontró el elemento para mover el cursor: ${destino}`);
  return { x: caja.x + caja.width / 2, y: caja.y + caja.height / 2 };
}

/** Pantalla negra de sincronía: montar.sh la ubica con blackdetect. */
async function marcadorNegro(ms = 1200) {
  await page.evaluate(() => {
    const d = document.createElement('div');
    d.id = '__sincronia_demo';
    d.style.cssText = 'position:fixed;inset:0;background:#000;z-index:2147483647';
    document.documentElement.appendChild(d);
  });
  await dormir(150); // que el negro alcance a pintarse antes de tomar la hora
  const m = { tipo: 'marcador', inicio: Date.now(), fin: null };
  await dormir(ms);
  m.fin = Date.now();
  marcas.push(m);
  await page.evaluate(() => document.getElementById('__sincronia_demo')?.remove());
}

let error = null;
try {
  if (config.url) {
    await page.goto(config.url, { waitUntil: 'networkidle' });
    await dormir(1200);
  }
  if (config.sincronia) await marcadorNegro();
  await guion(page, u);
  await dormir(900); // cola: evita que el video corte en seco
} catch (e) {
  error = e;
  console.error('El guion falló:', e.message);
}
const tFin = Date.now();
if (escenaAbierta) escenaAbierta.fin = tFin;
for (const m of marcas) m.fin ??= tFin;

await context.close();
await browser.close();

// Renombrar el .webm que deja Playwright a un nombre estable.
//
// Se elige por fecha de modificación, no por orden alfabético: ordenando por nombre,
// una grabación anterior ya renombrada (por ejemplo `usuarios-escritorio.webm`) gana
// sobre el temporal recién escrito (`page@<hash>.webm`) y el script termina
// renombrando el video equivocado. Pasó de verdad: la toma de escritorio quedó
// publicada como la de móvil.
const webm = readdirSync(salida).filter((f) => f.endsWith('.webm')).map((f) => path.join(salida, f))
  .sort((a, b) => statSync(a).mtimeMs - statSync(b).mtimeMs).pop();
if (webm) {
  const destino = path.join(salida, `${nombre}-${perfil}.webm`);
  renameSync(webm, destino);
  console.log(destino);
  const archivoMarcas = path.join(salida, `${nombre}-${perfil}-marcas.json`);
  writeFileSync(archivoMarcas, JSON.stringify({ nombre, perfil, velocidad, t0, video: path.basename(destino), marcas }, null, 2));
  console.log(archivoMarcas);
}
process.exit(error ? 1 : 0);
