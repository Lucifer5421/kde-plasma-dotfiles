#!/usr/bin/env bash
# Aplica colores Material You al wallpaper actual.
# Utiliza la base de datos de Waywallen si está disponible, o una imagen directa.
# No instala paquetes automáticamente.
set -u

CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"
DB="$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
# Directorio donde guardas wallpapers (ajusta si usas otra ruta)
WALLPAPERS_DIR="${WALLPAPERS_DIR:-$HOME/Pictures/Wallpapers}"
[ -d "$WALLPAPERS_DIR" ] || WALLPAPERS_DIR="$HOME/wallpapers/fondos"
[ -d "$WALLPAPERS_DIR" ] || WALLPAPERS_DIR="$HOME/fondos"

have() { command -v "$1" >/dev/null 2>&1; }
pm_detect() {
  if have pacman; then echo pacman; elif have apt-get; then echo apt; elif have dnf; then echo dnf; else echo unknown; fi
}
show_install_hint() {
  local name="$1" arch="$2" deb="$3" fed="$4"
  echo "Falta dependencia: $name" >&2
  case "$(pm_detect)" in
    pacman) echo "  Arch:   sudo pacman -S --needed $arch" >&2 ;;
    debian) echo "  Debian: sudo apt install $deb" >&2 ;;
    fedora) echo "  Fedora: sudo dnf install $fed" >&2 ;;
    *)      echo "  Arch:   sudo pacman -S --needed $arch" >&2
            echo "  Debian: sudo apt install $deb" >&2
            echo "  Fedora: sudo dnf install $fed" >&2 ;;
  esac
}

# ---- NUEVO: Modo standalone con imagen directa ----
apply_wallpaper_material_you() {
  local img_file="$1"
  # Si no recibimos argumento, intentamos usar Waywallen; si no, usamos la imagen directa
  if [[ -z "$img_file" ]]; then
    # Intento con Waywallen (DB + config)
    if have sqlite3 && [[ -f "$DB" ]]; then
      log "Usando base de datos Waywallen para seleccionar wallpaper..."
    else
      log "No hay base de datos Waywallen; aplicando colores a la imagen directa."
    fi
    # Si la imagen existe en wallpapers/fondos, úsala
    if [[ -f "$WALLPAPERS_DIR/$img_file" ]] || [[ -f "$HOME/fondos/$img_file" ]]; then
      img_file=""
    fi
  fi

  # Aplicar sqlite3 + ImageMagick + kde-material-you-colors si están disponibles
  if ! have sqlite3; then
    echo "Falta dependencia: sqlite3" >&2
    echo "  Arch:   sudo pacman -S sqlite3" >&2
    echo "  Debian: sudo apt install sqlite3" >&2
    echo "  Fedora: sudo dnf install sqlite3" >&2
    exit 1
  fi
  if ! have convert && ! have magick; then
    echo "Falta dependencia: ImageMagick (convert/magick)" >&2
    echo "  Arch:   sudo pacman -S imagemagick" >&2
    echo "  Debian: sudo apt install imagemagick" >&2
    echo "  Fedora: sudo dnf install ImageMagick" >&2
    exit 1
  fi
  if [[ -n "$img_file" && -f "$img_file" ]]; then
    if have magick; then magick "${img_file}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg
    else convert "${img_file}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg; fi
    kde-material-you-colors --file /tmp/current_wallpaper.jpg 2>/dev/null || echo "Advertencia: kde-material-you-colors no disponible."
  else
    echo "No se proporcionó una imagen válida." >&2
    exit 1
  fi
}

# ---- Comportamiento por defecto: Waywallen si está disponible ----
# Dependencias base
if ! have sqlite3; then
  echo "Falta dependencia: sqlite3" >&2
  echo "  Arch:   sudo pacman -S sqlite3" >&2
  echo "  Debian: sudo apt install sqlite3" >&2
  echo "  Fedora: sudo dnf install sqlite3" >&2
  exit 1
fi
if ! have convert && ! have magick; then
  echo "Falta dependencia: ImageMagick (convert/magick)" >&2
  echo "  Arch:   sudo pacman -S imagemagick" >&2
  echo "  Debian: sudo apt install imagemagick" >&2
  echo "  Fedora: sudo dnf install ImageMagick" >&2
  exit 1
fi
if ! have kde-material-you-colors; then
  echo "Falta dependencia: kde-material-you-colors" >&2
  echo "  Arch (AUR):  yay -S kde-material-you-colors (o paru)" >&2
  echo "  (usuario): python3 -m pip install --user kde-material-you-colors" >&2
  exit 1
fi

# Leer ID del último wallpaper desde la config de Waywallen (si existe)
ID="${1:-$(grep -m1 '^last_wallpaper' "$CFG" 2>/dev/null | sed 's/[^0-9]//g')}"

# Si no hay ID y no hay arg, intentar leer de WALLPAPERS_DIR
if [[ -z "$ID" ]]; then
  # Intentar obtener último wallpaper de la lista de archivos en wallpapers/fondos
  if [[ -d "$WALLPAPERS_DIR" ]]; then
    ID=$(ls -1 "$WALLPAPERS_DIR" | head -1 || true)
  fi
fi

[ -n "$ID" ] || { echo "No se pudo determinar el ID del wallpaper." >&2; exit 1; }

IMG=$(sqlite3 "$DB" "SELECT l.path || '/' || i.path FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")
PREVIEW=$(sqlite3 "$DB" "SELECT CASE WHEN IFNULL(i.preview_path,'')<>'' THEN l.path||'/'||i.preview_path ELSE '' END FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")

# Traducir la ruta del portal de Flatpak a la ruta real (configurable)
IMG=$(echo "$IMG" | sed -E "s#/run/user/[0-9]+/doc/[^/]+/fondos#$WALLPAPERS_DIR#")

# Escenas y web: usar su imagen de vista previa
[ -n "$PREVIEW" ] && [ -f "$PREVIEW" ] && IMG="$PREVIEW"

# Si es una escena/carpeta de Wallpaper Engine, buscar su imagen de vista previa
if [ -d "$IMG" ]; then
    IMG=$(find "$IMG" -maxdepth 1 -iname 'preview.*' | head -1)
elif [ ! -f "$IMG" ] && [ -f "$PREVIEW" ]; then
    IMG="$PREVIEW"
fi
[ -f "$IMG" ] || exit 1

if have magick; then magick "${IMG}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg
else convert "${IMG}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg; fi
kde-material-you-colors --file /tmp/current_wallpaper.jpg