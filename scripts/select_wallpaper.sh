#!/usr/bin/env bash
# Selector de fondos (Waywallen) - wrapper portable.
# No instala paquetes automáticamente.
# Flujo original: lancia Waywallen, monitoriza last_wallpaper y llama wallpaper_colors.sh.
set -euo pipefail

CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"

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
    dnf)    echo "  Fedora: sudo dnf install $fed" >&2 ;;
    *)      echo "  Arch:   sudo pacman -S --needed $arch" >&2
            echo "  Debian: sudo apt install $deb" >&2
            echo "  Fedora: sudo dnf install $fed" >&2 ;;
  esac
}

ensure_flatpak() {
  if have flatpak; then return 0; fi
  show_install_hint "flatpak" "flatpak" "flatpak" "flatpak"
  return 1
}

# NEW: ofrecer alternativa local si Waywallen no está disponible
select_local_wallpaper() {
  # Selecciona una imagen de ~/wallpapers/fondos y la aplica con plasma-apply-wallpaperimage o wallpaper_colors.sh
  local img_dir="${1:-$HOME/wallpapers/fondos}"
  if [[ ! -d "$img_dir" ]]; then
    echo "Directorio de wallpapers no encontrado: $img_dir" >&2
    echo "Usa './install.sh --install-deps' para asegurarte de que los assets existen." >&2
    return 1
  fi

  local img
  img=$(ls -1 "$img_dir" 2>/dev/null | head -1 || true)
  if [[ -z "$img" ]]; then
    echo "No hay imágenes en $img_dir" >&2
    return 1
  fi

  echo "Seleccionado: $img"
  # Intentar aplicar con plasma-apply-wallpaperimage (si está disponible)
  if command -v plasma-apply-wallpaperimage >/dev/null 2>&1; then
    plasma-apply-wallpaperimage "$img_dir/$img" && echo "Wallpaper aplicado con plasma-apply-wallpaperimage."
    # También intentar actualizar colores Material You si hay dependencias
    if have sqlite3 && have convert && have kde-material-you-colors; then
      kde-material-you-colors --file "$img_dir/$img" 2>/dev/null || true
    fi
  else
    # Fallback: aplicar directamente con wallpaper_colors.sh si tiene la imagen
    if [[ -f "$HOME/.local/bin/wallpaper_colors.sh" ]]; then
      "$HOME/.local/bin/wallpaper_colors.sh" "$img" || echo "wallpaper_colors.sh falló o no tiene DB Waywallen."
    else
      echo "No se plasma-apply-wallpaperimage ni wallpaper_colors.sh disponibles."
      echo "Para usar el selector original, instala Waywallen: flatpak install flathub org.waywallen.waywallen"
    fi
  fi
}

# Flujo original: Waywallen
if ! ensure_flatpak; then
  echo "Falta flatpak. Instala: flatpak install flathub org.waywallen.waywallen" >&2
  # Ofrecer alternativa local sin salir necesariamente
  echo "¿Deseas intentar el selector local de wallpapers? [s/N]: "
  read -r ans || true
  [[ "$ans" =~ ^[sS]$ ]] && select_local_wallpaper || echo "Saliendo. Para usar el selector original, instala Waywallen."
  exit 1
fi

if ! flatpak info org.waywallen.waywallen >/dev/null 2>&1; then
  echo "Falta Waywallen (org.waywallen.waywallen)." >&2
  echo "  Instalar: flatpak install flathub org.waywallen.waywallen" >&2
  # Ofrecer alternativa local
  echo "¿Deseas intentar el selector local de wallpapers? [s/N]: "
  read -r ans || true
  [[ "$ans" =~ ^[sS]$ ]] && select_local_wallpaper || exit 1
  exit 1
fi

flatpak kill org.waywallen.waywallen 2>/dev/null || true
sleep 1

pkill -f "select_wallpaper_watch" 2>/dev/null || true

(
  exec -a select_wallpaper_watch bash -c '
    CFG="'"$CFG"'"
    last=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
    while true; do
      now=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
      if [ -n "$now" ] && [ "$now" != "$last" ]; then
        last="$now"
        "$HOME/.local/bin/wallpaper_colors.sh" || true
      fi
      sleep 2
    done
  '
) &

exec flatpak run org.waywallen.waywallen