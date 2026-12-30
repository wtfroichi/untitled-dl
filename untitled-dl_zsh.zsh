#!/usr/bin/env zsh
emulate -L zsh
setopt ERR_EXIT PIPE_FAIL NO_UNSET

readonly VERSION="1.0.0"
readonly USER_AGENT="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

zmodload zsh/zutil

print_banner() {
  cat << 'EOF'
              _   _ _   _          _           _ _ 
  _   _ _ __ | |_(_) |_| | ___  __| |       __| | |

 | | | | '_ \| __| | __| |/ _ \/ _` |_____ / _` | |
 | |_| | | | | |_| | |_| |  __/ (_| |_____| (_| | |
  \__,_|_| |_|\__|_|\__|_|\___|\__,_|      \__,_|_|
                                                   
EOF
  print -P "  untitled.stream CLI Archiver v${VERSION} (zsh)\n"
}

usage() {
  cat << EOF
Uso: ${0:t} [opciones] <URL_DEL_PROYECTO>

Opciones:
  -o, --output <dir>      Directorio de salida (por defecto: .)
  -c, --cookie <valor>    Valor de la cookie cf_clearance
  -h, --help              Muestra esta ayuda

Ejemplo:
  ${0:t} -o ~/Music "https://untitled.stream"
EOF
}

log_info() { print -r -- "[INFO] $1"; }
log_ok()   { print -r -- "[ OK ] $1"; }
log_warn() { print -u2 -r -- "[WARN] $1"; }
log_err()  { print -u2 -r -- "[ERR ] $1"; }

typeset -a opt_out opt_cookie opt_help
zparseopts -D -E -F -- \
  o:=opt_out -output:=opt_out \
  c:=opt_cookie -cookie:=opt_cookie \
  h=opt_help -help=opt_help || { usage; exit 1; }

print_banner

if (( ${#opt_help} )); then
  usage
  exit 0
fi

if (( $# < 1 )); then
  log_err "Falta la URL del proyecto."
  usage
  exit 1
fi

readonly PROJECT_URL="$1"
readonly OUTPUT_DIR="${opt_out[-1]:-.}"
readonly CF_COOKIE="${opt_cookie[-1]:-}"

for cmd in curl python3 ffmpeg; do
  if (( ! $+commands[$cmd] )); then
    log_err "Dependencia requerida no encontrada: $cmd"
    exit 1
  fi
done

typeset -a curl_headers
curl_headers=(
  -H "Referer: https://untitled.stream"
  -H "Origin: https://untitled.stream"
  -A "$USER_AGENT"
)
[[ -n "$CF_COOKIE" ]] && curl_headers+=(-H "Cookie: cf_clearance=$CF_COOKIE")

readonly WORK_DIR=$(mktemp -d)
trap 'rm -rf -- "$WORK_DIR"' EXIT

log_info "Descargando pagina del proyecto..."
curl -fsSL "${curl_headers[@]}" "$PROJECT_URL" -o "$WORK_DIR/page.html"

if grep -q "Just a moment..." "$WORK_DIR/page.html"; then
  log_err "Cloudflare bloqueo la peticion. Usa -c <cf_clearance> para autenticar."
  exit 1
fi

log_info "Extrayendo metadatos y lista de pistas..."
python3 - "$WORK_DIR/page.html" "$WORK_DIR/manifest.json" << 'PYEOF'
import sys, re, json, html

html_path, out_path = sys.argv[1], sys.argv[2]
text = html.unescape(open(html_path, encoding="utf-8", errors="ignore").read())

art_m = re.search(r'https://sb\.untitled\.stream/storage/v1/object/sign/private-project-art/[^"\'\s\\]+', text)
uuid_m = re.search(r'([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})', text)
title_m = re.search(r'<meta property="og:title" content="([^"]+)"', text)
artist_m = re.search(r'"artistName"\s*:\s*"([^"]+)"', text) or re.search(r'"displayName"\s*:\s*"([^"]+)"', text)

album_title = title_m.group(1).split(" - ")[0].strip() if title_m else "untitled_album"
artist = artist_m.group(1) if artist_m else "Unknown Artist"
project_uuid = uuid_m.group(1) if uuid_m else ""

mp3_files = list(dict.fromkeys(re.findall(r'([A-Za-z0-9_-]{15,30}\.mp3)', text)))
track_titles = re.findall(r'"title"\s*:\s*"([^"]+)"', text)
if track_titles and track_titles[0] == album_title:
    track_titles = track_titles[1:]

tracks = [
    {
        "index": idx,
        "title": track_titles[idx - 1] if idx - 1 < len(track_titles) else f"Track {idx:02d}",
        "object_path": f"{project_uuid}%2F{fname}"
    }
    for idx, fname in enumerate(mp3_files, 1)
]

with open(out_path, "w", encoding="utf-8") as f:
    json.dump({
        "album": album_title,
        "artist": artist,
        "cover_url": art_m.group(0) if art_m else "",
        "tracks": tracks
    }, f, ensure_ascii=False, indent=2)
PYEOF

typeset -A meta
while IFS='=' read -r k v; do
  meta[$k]="$v"
done < <(python3 -c "
import json
d = json.load(open('$WORK_DIR/manifest.json'))
print(f'album={d[\"album\"]}')
print(f'artist={d[\"artist\"]}')
print(f'cover={d[\"cover_url\"]}')
print(f'total={len(d[\"tracks\"])}')
")

if (( meta[total] == 0 )); then
  log_err "No se encontraron pistas en el proyecto."
  exit 1
fi

readonly SAFE_ALBUM="${meta[album]//[\/\\?%*:|\"<>]/-}"
readonly TARGET_DIR="${OUTPUT_DIR}/${SAFE_ALBUM}"
mkdir -p "$TARGET_DIR"

log_ok "Album: ${meta[album]} | Artista: ${meta[artist]} | Pistas: ${meta[total]}"
log_info "Carpeta de salida: $TARGET_DIR"

integer has_cover=0
if [[ -n "${meta[cover]}" ]]; then
  log_info "Descargando imagen de portada..."
  if curl -fsSL "${curl_headers[@]}" "${meta[cover]}" -o "$WORK_DIR/cover.jpg"; then
    if ! grep -q "Just a moment..." "$WORK_DIR/cover.jpg"; then
      cp "$WORK_DIR/cover.jpg" "$TARGET_DIR/cover.jpg"
      has_cover=1
      log_ok "Portada guardada: cover.jpg"
    else
      log_warn "Cloudflare impidio descargar la portada."
    fi
  fi
fi

python3 -c "
import json
for t in json.load(open('$WORK_DIR/manifest.json'))['tracks']:
    print(f\"{t['index']}\t{t['object_path']}\t{t['title']}\")
" | while IFS=$'\t' read -r idx obj_path title; do
  num="${(l:2::0:)idx}"
  safe_title="${title//[\/\\?%*:|\"<>]/-}"
  raw_mp3="$WORK_DIR/${num}_raw.mp3"
  final_mp3="$TARGET_DIR/${num} - ${safe_title}.mp3"

  log_info "[${num}/${meta[total]}] Obteniendo enlace: $title"
  api_url="https://untitled.stream{obj_path}/signedUrl?durationInSeconds=10800&cacheBufferInSeconds=600"

  signed_json=$(curl -fsSL "${curl_headers[@]}" "$api_url")
  signed_url=$(print -r -- "$signed_json" | python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('signedUrl') or d.get('url') or '')")

  if [[ -z "$signed_url" ]]; then
    log_err "Fallo al resolver la URL firmada para: $title"
    continue
  fi

  curl -fsSL "${curl_headers[@]}" "$signed_url" -o "$raw_mp3"

  if head -c 15 "$raw_mp3" | grep -q "<!DOCTYPE html>"; then
    log_err "Cloudflare bloqueo la descarga de '$title'. Ejecuta el comando pasando -c <cf_clearance>."
    exit 1
  fi

  typeset -a ff_args
  ff_args=(-y -i "$raw_mp3")
  if (( has_cover )); then
    ff_args+=(-i "$TARGET_DIR/cover.jpg" -map 0:a -map 1:v)
  fi
  ff_args+=(
    -c copy -id3v2_version 3
    -metadata "title=$title"
    -metadata "artist=${meta[artist]}"
    -metadata "album=${meta[album]}"
    -metadata "track=${idx}/${meta[total]}"
    "$final_mp3" -loglevel error
  )

  ffmpeg "${ff_args[@]}"
  log_ok "[${num}/${meta[total]}] Completado: ${num} - ${safe_title}.mp3"
done

log_ok "Proceso finalizado correctamente en: $TARGET_DIR"

