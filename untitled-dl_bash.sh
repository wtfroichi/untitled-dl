#!/usr/bin/env bash
set -euo pipefail

VERSION="1.0.0"
USER_AGENT="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
CF_COOKIE=""
OUTPUT_DIR="."

print_banner() {
  cat << 'EOF'
              _   _ _   _          _           _ _ 
  _   _ _ __ | |_(_) |_| | ___  __| |       __| | |

 | | | | '_ \| __| | __| |/ _ \/ _` |_____ / _` | |
 | |_| | | | | |_| | |_| |  __/ (_| |_____| (_| | |
  \__,_|_| |_|\__|_|\__|_|\___|\__,_|      \__,_|_|
                                                   
EOF
  printf "  untitled.stream CLI Archiver v%s (bash)\n\n" "$VERSION"
}

usage() {
  cat << EOF
Uso: $(basename "$0") [opciones] <URL_DEL_PROYECTO>

Opciones:
  -o <dir>      Directorio de salida (por defecto: directorio actual)
  -c <cookie>   Valor de la cookie cf_clearance (si Cloudflare bloquea la descarga)
  -h            Muestra esta ayuda

Ejemplo:
  $(basename "$0") -o ./descargas "https://untitled.stream"
EOF
}

log_info() { printf "[INFO] %s\n" "$1"; }
log_ok()   { printf "[ OK ] %s\n" "$1"; }
log_warn() { printf "[WARN] %s\n" "$1" >&2; }
log_err()  { printf "[ERR ] %s\n" "$1" >&2; }

check_deps() {
  local deps=("curl" "python3" "ffmpeg")
  for cmd in "${deps[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      log_err "Dependencia requerida no encontrada: $cmd"
      exit 1
    fi
  done
}

while getopts ":o:c:h" opt; do
  case "$opt" in
    o) OUTPUT_DIR="$OPTARG" ;;
    c) CF_COOKIE="$OPTARG" ;;
    h) print_banner; usage; exit 0 ;;
    :) log_err "La opcion -$OPTARG requiere un argumento."; exit 1 ;;
    \?) log_err "Opcion invalida: -$OPTARG"; usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

print_banner

if [[ $# -lt 1 ]]; then
  log_err "Debes proporcionar la URL del proyecto."
  usage
  exit 1
fi

PROJECT_URL="$1"
check_deps

CURL_HEADERS=(-H "Referer: https://untitled.stream" -H "Origin: https://untitled.stream" -A "$USER_AGENT")
if [[ -n "$CF_COOKIE" ]]; then
  CURL_HEADERS+=(-H "Cookie: cf_clearance=$CF_COOKIE")
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

log_info "Obteniendo metadatos del proyecto..."
curl -fsSL "${CURL_HEADERS[@]}" "$PROJECT_URL" -o "$WORK_DIR/page.html"

if grep -q "Just a moment..." "$WORK_DIR/page.html"; then
  log_err "Cloudflare bloqueo la peticion inicial. Pasa la cookie con -c <cf_clearance>."
  exit 1
fi

log_info "Analizando estructura de pistas y portada..."
python3 - "$WORK_DIR/page.html" "$WORK_DIR/manifest.json" << 'PYEOF'
import sys, re, json, html

html_path, out_path = sys.argv[1], sys.argv[2]
raw = open(html_path, encoding="utf-8", errors="ignore").read()
text = html.unescape(raw)

# Extraer portada
art_match = re.search(r'https://sb\.untitled\.stream/storage/v1/object/sign/private-project-art/[^"\'\s\\]+', text)
cover_url = art_match.group(0) if art_match else ""

# Extraer UUID del proyecto
uuid_match = re.search(r'([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})', text)
project_uuid = uuid_match.group(1) if uuid_match else ""

# Extraer titulo y artista desde meta tags o encabezados
title_m = re.search(r'<meta property="og:title" content="([^"]+)"', text)
album_title = title_m.group(1).split(" - ")[0].strip() if title_m else "untitled_album"

artist_m = re.search(r'"artistName"\s*:\s*"([^"]+)"', text) or re.search(r'"displayName"\s*:\s*"([^"]+)"', text)
artist = artist_m.group(1) if artist_m else "Unknown Artist"

# Extraer nombres de archivo MP3 y titulos de pistas en orden
mp3_files = list(dict.fromkeys(re.findall(r'([A-Za-z0-9_-]{15,30}\.mp3)', text)))
track_titles = re.findall(r'"title"\s*:\s*"([^"]+)"', text)
# Filtrar posible titulo del album si aparece primero
if track_titles and track_titles[0] == album_title:
    track_titles = track_titles[1:]

tracks = []
for idx, fname in enumerate(mp3_files, 1):
    t_title = track_titles[idx - 1] if idx - 1 < len(track_titles) else f"Track {idx:02d}"
    tracks.append({
        "index": idx,
        "title": t_title,
        "object_path": f"{project_uuid}%2F{fname}"
    })

manifest = {
    "album": album_title,
    "artist": artist,
    "cover_url": cover_url,
    "tracks": tracks
}

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=2)
PYEOF

ALBUM_NAME=$(python3 -c "import json; print(json.load(open('$WORK_DIR/manifest.json'))['album'])")
ARTIST_NAME=$(python3 -c "import json; print(json.load(open('$WORK_DIR/manifest.json'))['artist'])")
COVER_URL=$(python3 -c "import json; print(json.load(open('$WORK_DIR/manifest.json'))['cover_url'])")
TOTAL_TRACKS=$(python3 -c "import json; print(len(json.load(open('$WORK_DIR/manifest.json'))['tracks']))")

if [[ "$TOTAL_TRACKS" -eq 0 ]]; then
  log_err "No se encontraron pistas en la pagina. Verifica la URL o si el proyecto es privado."
  exit 1
fi

SAFE_ALBUM=$(printf "%s" "$ALBUM_NAME" | tr '/\\?%*:|"<>' '-')
TARGET_DIR="$OUTPUT_DIR/$SAFE_ALBUM"
mkdir -p "$TARGET_DIR"

log_ok "Proyecto: $ALBUM_NAME - $ARTIST_NAME ($TOTAL_TRACKS pistas)"
log_info "Directorio de destino: $TARGET_DIR"

HAS_COVER=0
if [[ -n "$COVER_URL" ]]; then
  log_info "Descargando portada..."
  if curl -fsSL "${CURL_HEADERS[@]}" "$COVER_URL" -o "$WORK_DIR/cover.jpg"; then
    if ! grep -q "Just a moment..." "$WORK_DIR/cover.jpg"; then
      cp "$WORK_DIR/cover.jpg" "$TARGET_DIR/cover.jpg"
      HAS_COVER=1
      log_ok "Portada guardada como cover.jpg"
    else
      log_warn "Cloudflare bloqueo la descarga de la portada."
    fi
  fi
fi

python3 -c "
import json
data = json.load(open('$WORK_DIR/manifest.json'))
for t in data['tracks']:
    print(f\"{t['index']}\t{t['object_path']}\t{t['title']}\")
" | while IFS=$'\t' read -r idx obj_path title; do
  num=$(printf "%02d" "$idx")
  safe_title=$(printf "%s" "$title" | tr '/\\?%*:|"<>' '-')
  raw_mp3="$WORK_DIR/${num}_raw.mp3"
  final_mp3="$TARGET_DIR/${num} - ${safe_title}.mp3"

  log_info "[$num/$TOTAL_TRACKS] Solicitando URL firmada: $title"
  api_url="https://untitled.stream{obj_path}/signedUrl?durationInSeconds=10800&cacheBufferInSeconds=600"
  
  signed_json=$(curl -fsSL "${CURL_HEADERS[@]}" "$api_url")
  signed_url=$(printf "%s" "$signed_json" | python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('signedUrl') or d.get('url') or '')")

  if [[ -z "$signed_url" ]]; then
    log_err "No se pudo obtener la URL firmada para: $title"
    continue
  fi

  curl -fsSL "${CURL_HEADERS[@]}" "$signed_url" -o "$raw_mp3"

  if head -c 15 "$raw_mp3" | grep -q "<!DOCTYPE html>"; then
    log_err "Cloudflare bloqueo la descarga de '$title'. Ejecuta el script con -c <cf_clearance>."
    exit 1
  fi

  if [[ "$HAS_COVER" -eq 1 ]]; then
    ffmpeg -y -i "$raw_mp3" -i "$TARGET_DIR/cover.jpg" -map 0:a -map 1:v -c copy -id3v2_version 3 \
      -metadata title="$title" \
      -metadata artist="$ARTIST_NAME" \
      -metadata album="$ALBUM_NAME" \
      -metadata track="$idx/$TOTAL_TRACKS" \
      "$final_mp3" -loglevel error
  else
    ffmpeg -y -i "$raw_mp3" -c copy -id3v2_version 3 \
      -metadata title="$title" \
      -metadata artist="$ARTIST_NAME" \
      -metadata album="$ALBUM_NAME" \
      -metadata track="$idx/$TOTAL_TRACKS" \
      "$final_mp3" -loglevel error
  fi

  log_ok "[$num/$TOTAL_TRACKS] Guardada: ${num} - ${safe_title}.mp3"
done

log_ok "Descarga completada en: $TARGET_DIR"

