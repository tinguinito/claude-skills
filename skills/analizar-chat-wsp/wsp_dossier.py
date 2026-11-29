#!/usr/bin/env python3
"""
wsp-dossier: convierte un export de WhatsApp (zip o carpeta) en un dossier
markdown legible: el chat linealizado con los audios ya transcritos inline y
las imagenes listadas con su ruta para que el agente las lea directo.

Transcripcion 100% local con whisper.cpp (Metal en Apple Silicon). Sin API,
sin costo, sin que el contenido privado salga del Mac.

Uso:
    python3 wsp_dossier.py "~/Downloads/WhatsApp Chat - Nombre.zip"
    python3 wsp_dossier.py entrada.zip --salida ~/ruta/dossier.md
    python3 wsp_dossier.py entrada.zip --modelo medium   # mas rapido, menos preciso (hay que descargarlo)
    python3 wsp_dossier.py video.mp4                     # un video, GIF o audio suelto

Requisitos: brew install whisper-cpp ffmpeg  +  un modelo ggml en MODELOS_DIR.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

MODELOS_DIR = Path.home() / ".cache" / "whisper-models"
CACHE_DIR = Path.home() / ".cache" / "wsp-dossier"
MODELO_DEFECTO = "large-v3-turbo-q5_0"  # medido 17/08/2026 (35 audios reales): el turbo es igual o mejor para notas de voz de WhatsApp;
# large-v3-q5_0 queda instalado para audio largo/limpio via --modelo large-v3-q5_0

EXT_AUDIO = {".opus", ".ogg", ".m4a", ".mp3", ".wav", ".aac", ".amr", ".mp4a"}
EXT_IMAGEN = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".gif"}
EXT_VIDEO = {".mp4", ".mov", ".3gp", ".avi", ".mkv"}

# Formato iOS:      [23-07-26, 10:44:03] Autor: texto
# Formato Android:  23/07/2026, 10:44 - Autor: texto
RE_LINEA_IOS = re.compile(
    r"^‎?\[(?P<fecha>\d{1,2}[-/]\d{1,2}[-/]\d{2,4}),\s*(?P<hora>\d{1,2}:\d{2}(?::\d{2})?)\s*(?P<ampm>[ap]\.?\s?m\.?)?\]\s*"
    r"(?P<autor>[^:]{1,80}?):\s?(?P<texto>.*)$",
    re.IGNORECASE,
)
RE_LINEA_ANDROID = re.compile(
    r"^(?P<fecha>\d{1,2}/\d{1,2}/\d{2,4}),\s*(?P<hora>\d{1,2}:\d{2}(?::\d{2})?)\s*(?P<ampm>[ap]\.?\s?m\.?)?\s*-\s*"
    r"(?P<autor>[^:]{1,80}?):\s?(?P<texto>.*)$",
    re.IGNORECASE,
)
# <adjunto: archivo.opus>  /  archivo.opus (file attached)
RE_ADJUNTO = re.compile(
    r"[<‎]*\s*(?:adjunto|attached|archivo adjunto)\s*:\s*(?P<nombre>[^>\n]+?)\s*>"
    r"|(?P<nombre2>[\w\-. ]+\.\w{2,5})\s*\((?:archivo adjunto|file attached)\)",
    re.IGNORECASE,
)
# Links pegados en el chat. El script no los abre: los lista para que el agente
# los abra uno por uno (un link suele ser el documento, la publicación o el sitio
# del que habla el chat, y sin abrirlo el análisis queda con huecos).
RE_URL = re.compile(r"https?://[^\s<>\]\)\"']+", re.IGNORECASE)

# Ruido que WhatsApp inserta y no aporta al analisis
RUIDO = (
    "los mensajes y las llamadas están cifrados",
    "messages and calls are end-to-end encrypted",
    "es un contacto.",
    "is a contact.",
)


@dataclass
class Mensaje:
    fecha: str
    hora: str
    autor: str
    texto: str
    adjunto: str | None = None
    tipo: str = "texto"        # texto | audio | imagen | video | documento
    transcripcion: str | None = None
    continuacion: list[str] = field(default_factory=list)
    # Videos mudos: grabaciones de pantalla sin narración. Se resuelven mirándolos,
    # no transcribiéndolos (ver `hoja_de_contactos`).
    mudo: bool = False
    hoja: str | None = None    # ruta al contact sheet, si el video vino mudo

    @property
    def cuerpo(self) -> str:
        partes = [self.texto] + self.continuacion
        return "\n".join(p for p in partes if p.strip())


# ---------------------------------------------------------------- utilidades

def log(msg: str) -> None:
    print(f"  {msg}", file=sys.stderr, flush=True)


def requiere(binario: str, ayuda: str) -> None:
    if shutil.which(binario) is None:
        sys.exit(f"error: falta '{binario}'. Instalalo con: {ayuda}")


def sha_archivo(ruta: Path) -> str:
    h = hashlib.sha256()
    with ruta.open("rb") as f:
        for bloque in iter(lambda: f.read(1 << 20), b""):
            h.update(bloque)
    return h.hexdigest()[:16]


def preparar_entrada(entrada: Path, destino: Path) -> Path:
    """Devuelve la carpeta con los archivos del export (extrae si es zip)."""
    if entrada.is_dir():
        return entrada
    if entrada.suffix.lower() != ".zip":
        sys.exit(f"error: '{entrada}' no es un .zip ni una carpeta")
    destino.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(entrada) as z:
        z.extractall(destino)
    return destino


def hallar_chat_txt(carpeta: Path) -> Path:
    candidatos = sorted(carpeta.rglob("*.txt"))
    if not candidatos:
        sys.exit(f"error: no encontre ningun .txt en {carpeta}")
    # WhatsApp lo llama _chat.txt (iOS) o "Chat de WhatsApp con X.txt" (Android)
    for c in candidatos:
        if c.name == "_chat.txt":
            return c
    return max(candidatos, key=lambda p: p.stat().st_size)


def clasificar(nombre: str) -> str:
    ext = Path(nombre).suffix.lower()
    if ext in EXT_AUDIO:
        return "audio"
    if ext in EXT_IMAGEN:
        return "imagen"
    if ext in EXT_VIDEO:
        return "video"
    return "documento"


# ------------------------------------------------------------------- parseo

def parsear_chat(ruta_txt: Path) -> tuple[list[Mensaje], str]:
    crudo = ruta_txt.read_text(encoding="utf-8", errors="replace")
    mensajes: list[Mensaje] = []
    formato = "desconocido"

    for linea in crudo.splitlines():
        linea = linea.replace("‎", "").replace("‏", "").rstrip()
        if not linea:
            continue

        m = RE_LINEA_IOS.match(linea)
        if m:
            formato = "ios"
        else:
            m = RE_LINEA_ANDROID.match(linea)
            if m:
                formato = "android"

        if not m:
            # linea de continuacion de un mensaje multilinea
            if mensajes:
                mensajes[-1].continuacion.append(linea)
            continue

        texto = m.group("texto").strip()
        if any(r in texto.lower() for r in RUIDO):
            continue

        msg = Mensaje(
            fecha=m.group("fecha"),
            hora=m.group("hora"),
            autor=m.group("autor").strip(),
            texto=texto,
        )

        adj = RE_ADJUNTO.search(texto)
        if adj:
            nombre = (adj.group("nombre") or adj.group("nombre2") or "").strip()
            if nombre:
                msg.adjunto = nombre
                msg.tipo = clasificar(nombre)
                msg.texto = ""
        mensajes.append(msg)

    return mensajes, formato


# ------------------------------------------------------------- transcripcion

def ruta_modelo(nombre: str) -> Path:
    directo = MODELOS_DIR / nombre
    if directo.is_file():
        return directo
    candidato = MODELOS_DIR / f"ggml-{nombre}.bin"
    if candidato.is_file():
        return candidato
    disponibles = sorted(p.name for p in MODELOS_DIR.glob("*.bin")) if MODELOS_DIR.is_dir() else []
    sys.exit(
        f"error: no encontre el modelo '{nombre}' en {MODELOS_DIR}\n"
        f"  disponibles: {disponibles or 'ninguno'}\n"
        f"  descarga: curl -L -o {MODELOS_DIR}/ggml-{nombre}.bin \\\n"
        f'    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-{nombre}.bin?download=true"'
    )


# Bajo este volumen medio se considera que el video no tiene narración. Un video
# hablado de WhatsApp ronda los -35..-20 dB; una grabación de pantalla muda da -90.
UMBRAL_SILENCIO_DB = -60.0


def volumen_medio_db(ruta: Path) -> float | None:
    """Volumen medio en dB, o None si el archivo no tiene pista de audio.

    Por qué existe: whisper ALUCINA sobre el silencio. Con una grabación de pantalla
    muda devuelve, muy convencido, cosas como "Gracias por ver el video" o el crédito
    de una productora de subtítulos. Eso es peor que no transcribir: el dossier queda
    con texto plausible que nadie va a poner en duda, tapando lo que el video mostraba.
    Caso real (26-08-2026): el video con la prueba de un bug quedó registrado como
    "CC por Antarctica Films Argentina".
    """
    r = subprocess.run(
        ["ffmpeg", "-nostdin", "-i", str(ruta), "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True, text=True,
    )
    if "Stream #" in r.stderr and "Audio:" not in r.stderr:
        return None  # video sin pista de audio
    m = re.search(r"mean_volume:\s*(-?\d+(?:\.\d+)?) dB", r.stderr)
    return float(m.group(1)) if m else None


def hoja_de_contactos(video: Path, destino: Path, filas: int = 2, cols: int = 3) -> Path | None:
    """Rejilla de fotogramas de un video, para LEERLA con el tool `Read`.

    Un video mudo es evidencia visual pura: lo que hay que hacer con él es mirarlo.
    El script no lo interpreta, igual que con las imágenes: solo lo deja en un formato
    que el agente pueda abrir de una sola vez, en vez de N fotogramas sueltos.
    """
    destino.parent.mkdir(parents=True, exist_ok=True)
    if destino.is_file():
        return destino
    r = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "csv=p=0", str(video)],
        capture_output=True, text=True,
    )
    try:
        dur = float(r.stdout.strip())
    except (ValueError, AttributeError):
        return None
    # Un fotograma por celda, repartidos a lo largo del video.
    paso = max(dur / (filas * cols + 1), 0.5)
    r = subprocess.run(
        ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(video),
         "-vf", f"fps=1/{paso:.3f},scale=380:-1,tile={cols}x{filas}",
         "-frames:v", "1", str(destino)],
        capture_output=True, text=True,
    )
    return destino if destino.is_file() else None


def transcribir(audio: Path, modelo: Path, idioma: str, hilos: int) -> str:
    """Transcribe un audio con whisper.cpp. Cachea por hash de contenido."""
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    clave = f"{sha_archivo(audio)}-{modelo.stem}-{idioma}"
    cache = CACHE_DIR / f"{clave}.txt"
    if cache.is_file():
        log(f"cache  {audio.name}")
        return cache.read_text(encoding="utf-8").strip()

    log(f"transcribiendo {audio.name} ...")
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "audio.wav"
        r = subprocess.run(
            ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(audio),
             "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", str(wav)],
            capture_output=True, text=True,
        )
        if r.returncode != 0 or not wav.is_file():
            return f"[ERROR ffmpeg: {r.stderr.strip()[:200]}]"

        salida = Path(tmp) / "out"
        r = subprocess.run(
            ["whisper-cli", "-m", str(modelo), "-f", str(wav), "-l", idioma,
             "-t", str(hilos), "--output-txt", "--output-file", str(salida),
             "--no-prints"],
            capture_output=True, text=True,
        )
        txt = salida.with_suffix(".txt")
        if r.returncode != 0 or not txt.is_file():
            return f"[ERROR whisper: {(r.stderr or r.stdout).strip()[:200]}]"

        texto = " ".join(txt.read_text(encoding="utf-8").split()).strip()

    cache.write_text(texto, encoding="utf-8")
    return texto or "[audio sin habla detectable]"


# ------------------------------------------------------------------- salida

def construir_dossier(mensajes: list[Mensaje], carpeta: Path, titulo: str,
                      formato: str, modelo: Path) -> str:
    autores: dict[str, int] = {}
    for m in mensajes:
        autores[m.autor] = autores.get(m.autor, 0) + 1

    conteo = {t: sum(1 for m in mensajes if m.tipo == t)
              for t in ("texto", "audio", "imagen", "video", "documento")}
    imagenes = [m for m in mensajes if m.tipo == "imagen"]
    documentos = [m for m in mensajes if m.tipo == "documento"]

    L: list[str] = []
    L.append(f"# Dossier de chat WhatsApp: {titulo}")
    L.append("")
    hablado = conteo["audio"] + conteo["video"]
    # La cabecera describe lo que REALMENTE se transcribió, no lo que venía en el export:
    # con --sin-video hay videos en el chat pero ninguno tiene transcripción.
    video_transcrito = any(m.tipo == "video" and m.transcripcion for m in mensajes)
    if hablado and modelo.name != "null":
        que = "Audios y videos transcritos" if video_transcrito else "Audios transcritos"
        L.append(f"> Generado por `wsp-dossier`. {que} localmente con "
                 f"whisper.cpp (`{modelo.name}`). Formato de export detectado: {formato}.")
        L.append("> Las transcripciones son automáticas: verifica una cita literal "
                 "contra el audio antes de usarla como prueba.")
    else:
        nota = ("audios sin transcribir (modo `--sin-audio`)" if hablado
                else "este export no trae audios ni videos")
        L.append(f"> Generado por `wsp-dossier`: {nota}. "
                 f"Formato de export detectado: {formato}.")
    L.append("")
    L.append("## Resumen del material")
    L.append("")
    L.append(f"- **Mensajes:** {len(mensajes)}")
    L.append(f"- **Participantes:** " + ", ".join(f"{a} ({n})" for a, n in
             sorted(autores.items(), key=lambda kv: -kv[1])))
    L.append("- **Adjuntos:** " + ", ".join(f"{k} {v}" for k, v in conteo.items() if v) or "- **Adjuntos:** ninguno")
    n_links = sum(len(RE_URL.findall(m.cuerpo)) for m in mensajes if m.tipo == "texto")
    if n_links:
        L.append(f"- **Links:** {n_links} (ver sección Links)")
    if mensajes:
        L.append(f"- **Rango:** {mensajes[0].fecha} {mensajes[0].hora} → "
                 f"{mensajes[-1].fecha} {mensajes[-1].hora}")
    L.append("")

    if imagenes:
        L.append("## Imágenes (leerlas con el tool `Read`)")
        L.append("")
        L.append("El script no interpreta imágenes: el agente las ve directo, sin API ni costo.")
        L.append("")
        for m in imagenes:
            L.append(f"- `{(carpeta / m.adjunto)}`: enviada por {m.autor}, {m.fecha} {m.hora}")
        L.append("")

    mudos = [m for m in mensajes if m.tipo == "video" and m.mudo and m.hoja]
    if mudos:
        L.append("## Videos sin narración (mirar los fotogramas con `Read`)")
        L.append("")
        L.append("Son grabaciones de pantalla sin voz. Transcribirlas no sirve (whisper alucina")
        L.append("sobre el silencio), así que de cada una se extrajo una rejilla de fotogramas.")
        L.append("**Suelen ser la mejor evidencia del chat:** muestran el error tal como ocurrió.")
        L.append("")
        for m in mudos:
            L.append(f"- `{m.hoja}`: de `{m.adjunto}`, enviado por {m.autor}, {m.fecha} {m.hora}")
        L.append("")

    links = [(m, u.rstrip(".,;:!?")) for m in mensajes if m.tipo == "texto"
             for u in RE_URL.findall(m.cuerpo)]
    if links:
        L.append("## Links (abrir cada uno antes de analizar)")
        L.append("")
        L.append("El script no abre los links. Antes de registrar un pendiente o declarar algo")
        L.append("como no identificado, abrir cada uno: suelen ser el documento o la página")
        L.append("de la que habla el chat.")
        L.append("")
        for m, u in links:
            L.append(f"- <{u}> (enviado por {m.autor}, {m.fecha} {m.hora})")
        L.append("")

    if documentos:
        L.append("## Documentos (leerlos con el tool `Read`)")
        L.append("")
        L.append("El script no los interpreta: el agente abre PDF, docx y planillas directo.")
        L.append("Una cotización o una ficha técnica adjunta suele traer el dato duro del chat.")
        L.append("")
        for m in documentos:
            L.append(f"- `{(carpeta / m.adjunto)}`: enviado por {m.autor}, {m.fecha} {m.hora}")
        L.append("")

    L.append("## Conversación completa")
    L.append("")
    fecha_actual = None
    for m in mensajes:
        if m.fecha != fecha_actual:
            fecha_actual = m.fecha
            L.append("")
            L.append(f"### {fecha_actual}")
            L.append("")

        cabecera = f"**[{m.hora}] {m.autor}:**"
        if m.tipo == "audio":
            L.append(f"{cabecera} 🎙️ _audio_ (`{m.adjunto}`)")
            L.append("")
            L.append(f"> {m.transcripcion or '[sin transcribir]'}")
            L.append("")
        elif m.tipo == "imagen":
            L.append(f"{cabecera} 🖼️ _imagen_ → `{m.adjunto}` (ver sección Imágenes)")
        elif m.tipo == "video":
            L.append(f"{cabecera} 🎬 _video_ (`{m.adjunto}`)")
            L.append("")
            if m.mudo:
                if m.hoja:
                    L.append(f"> **Video sin narración.** Mirar los fotogramas con `Read`: `{m.hoja}`")
                else:
                    L.append(f"> **Video sin narración** y no se pudo extraer la hoja de "
                             f"fotogramas. Abrir el archivo a mano: `{(carpeta / m.adjunto)}`")
            else:
                L.append(f"> {m.transcripcion or '[video sin transcribir]'}")
            L.append("")
        elif m.tipo == "documento":
            L.append(f"{cabecera} 📎 _documento_ → `{m.adjunto}` (ver sección Documentos)")
        else:
            cuerpo = m.cuerpo
            if "\n" in cuerpo:
                L.append(cabecera)
                L.append("")
                for linea in cuerpo.splitlines():
                    L.append(f"> {linea}")
                L.append("")
            else:
                L.append(f"{cabecera} {cuerpo}")

    L.append("")
    return "\n".join(L) + "\n"


# ---------------------------------------------------------- archivo suelto

def archivo_suelto(entrada: Path, salida: Path | None, modelo_nombre: str, idioma: str,
                   hilos: int) -> None:
    """Un video, GIF o audio suelto (no un export): mismo criterio que dentro del chat.

    Primero se mide el volumen. Si tiene voz, se transcribe; si es mudo (o es un GIF,
    que nunca trae audio), se saca la rejilla de fotogramas para mirarla con `Read`.
    Imprime la transcripción o la ruta de la rejilla, y si se pidió -o la deja en un .md.
    """
    requiere("ffmpeg", "brew install ffmpeg")
    ext = entrada.suffix.lower()
    es_gif = ext == ".gif"
    vol = None if es_gif else volumen_medio_db(entrada)
    mudo = es_gif or vol is None or vol <= UMBRAL_SILENCIO_DB
    lineas = [f"# {entrada.name}", ""]
    if mudo:
        motivo = "GIF" if es_gif else ("sin pista de audio" if vol is None else f"volumen medio {vol:.0f} dB")
        destino = (salida.parent if salida else entrada.parent) / f"{entrada.stem}-fotogramas.png"
        hoja = hoja_de_contactos(entrada, destino)
        log(f"sin narración ({motivo}): rejilla de fotogramas en vez de transcripción")
        lineas.append(f"> Sin narración ({motivo}). Mirar los fotogramas con `Read`: `{hoja}`"
                      if hoja else f"> Sin narración ({motivo}) y no se pudo extraer la rejilla.")
    else:
        requiere("whisper-cli", "brew install whisper-cpp")
        log(f"volumen medio {vol:.0f} dB: se transcribe")
        texto = transcribir(entrada, ruta_modelo(modelo_nombre), idioma, hilos)
        lineas.append("> Transcripción automática: verifica una cita literal contra el audio.")
        lineas.append("")
        lineas.append(texto)
    md = "\n".join(lineas) + "\n"
    if salida:
        salida.parent.mkdir(parents=True, exist_ok=True)
        salida.write_text(md, encoding="utf-8")
        print(salida)
    else:
        print(md)


# --------------------------------------------------------------------- main

def main() -> None:
    ap = argparse.ArgumentParser(
        description="Convierte un export de WhatsApp en un dossier markdown con audios transcritos.")
    ap.add_argument("entrada", help="ruta al .zip exportado por WhatsApp, a una carpeta ya extraida, "
                    "o a un video, GIF o audio suelto")
    ap.add_argument("--salida", "-o", help="ruta del .md de salida (default: junto a la entrada)")
    ap.add_argument("--modelo", "-m", default=MODELO_DEFECTO,
                    help=f"modelo ggml en {MODELOS_DIR} (default: {MODELO_DEFECTO}; "
                         "si no está descargado, el error trae el comando para bajarlo)")
    ap.add_argument("--idioma", "-l", default="es", help="idioma del audio (default: es)")
    ap.add_argument("--hilos", "-t", type=int, default=max(1, (os.cpu_count() or 4) - 2))
    ap.add_argument("--sin-audio", action="store_true", help="no transcribir (solo texto y listado)")
    ap.add_argument("--sin-video", action="store_true",
                    help="no transcribir el audio de los videos (pueden ser largos y lentos)")
    ap.add_argument("--json", dest="json_out", help="además, volcar los mensajes a este .json")
    args = ap.parse_args()

    entrada = Path(os.path.expanduser(args.entrada)).resolve()
    if not entrada.exists():
        sys.exit(f"error: no existe '{entrada}'")

    if entrada.is_file() and entrada.suffix.lower() in EXT_VIDEO | EXT_AUDIO | {".gif"}:
        salida_suelto = Path(os.path.expanduser(args.salida)).resolve() if args.salida else None
        archivo_suelto(entrada, salida_suelto, args.modelo, args.idioma, args.hilos)
        return

    requiere("ffmpeg", "brew install ffmpeg")
    modelo = Path("/dev/null")
    if not args.sin_audio:
        requiere("whisper-cli", "brew install whisper-cpp")
        modelo = ruta_modelo(args.modelo)

    titulo = entrada.stem.replace("WhatsApp Chat - ", "").strip()
    salida = Path(os.path.expanduser(args.salida)).resolve() if args.salida else \
        entrada.parent / f"dossier-{re.sub(r'[^a-zA-Z0-9]+', '-', titulo).strip('-').lower()}.md"

    # Un zip se extrae junto a la salida, para que las rutas de las imagenes
    # que el agente va a leer sigan existiendo despues de correr el script.
    carpeta = preparar_entrada(entrada, salida.parent / f"{salida.stem}-media")
    log(f"material en {carpeta}")

    mensajes, formato = parsear_chat(hallar_chat_txt(carpeta))
    log(f"{len(mensajes)} mensajes parseados (formato {formato})")

    if not args.sin_audio:
        # Los videos también se transcriben: ffmpeg extrae la pista de audio de un .mp4 con el
        # MISMO comando que usa para un .opus, así que no hacen falta dos rutas de código.
        # Antes solo se listaban, y el contenido hablado del video se perdía del dossier: en un
        # chat de trabajo, un video de alguien mostrando algo a cámara suele traer el dato clave.
        tipos = ["audio"] if args.sin_video else ["audio", "video"]
        audios = [m for m in mensajes if m.tipo in tipos]
        for i, m in enumerate(audios, 1):
            ruta = carpeta / m.adjunto
            if not ruta.is_file():
                # el export a veces anida el media en subcarpetas
                hallado = next(carpeta.rglob(m.adjunto), None)
                if hallado is None:
                    m.transcripcion = "[archivo de audio no encontrado en el export]"
                    continue
                ruta = hallado
            log(f"[{i}/{len(audios)}]")

            # Un video mudo NO se transcribe: whisper alucina sobre el silencio y el
            # dossier queda con texto inventado en lugar de lo que el video mostraba.
            # Se resuelve como lo que es, evidencia visual: una hoja de fotogramas
            # para que el agente la mire con `Read`.
            if m.tipo == "video":
                vol = volumen_medio_db(ruta)
                if vol is None or vol <= UMBRAL_SILENCIO_DB:
                    motivo = "sin pista de audio" if vol is None else f"volumen medio {vol:.0f} dB"
                    log(f"  video mudo ({motivo}): hoja de fotogramas en vez de transcripción")
                    hoja = hoja_de_contactos(
                        ruta, carpeta / "fotogramas" / f"{Path(m.adjunto).stem}.png")
                    m.mudo = True
                    m.hoja = str(hoja) if hoja else None
                    m.transcripcion = None
                    continue

            m.transcripcion = transcribir(ruta, modelo, args.idioma, args.hilos)

    salida.parent.mkdir(parents=True, exist_ok=True)
    salida.write_text(construir_dossier(mensajes, carpeta, titulo, formato, modelo),
                      encoding="utf-8")

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(
            [{k: v for k, v in m.__dict__.items() if k != "continuacion"} | {"cuerpo": m.cuerpo}
             for m in mensajes], ensure_ascii=False, indent=2), encoding="utf-8")

    print(salida)


if __name__ == "__main__":
    main()
