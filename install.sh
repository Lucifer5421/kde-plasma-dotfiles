#!/usr/bin/env bash
# kde-plasma-dotfiles installer (portable, KDE Plasma 6)
# - Detecta distro (sin instalar paquetes).
# - Detecta KDE Plasma 6 / sesión Wayland-X11 (informativo).
# - Comprueba dependencias por componente y muestra cómo instalarlas.
# - Crea backups con marca de tiempo antes de sobrescribir.
# - NO aplica hardware/locale por defecto.
# - NO instala paquetes automáticamente. NO usa sudo.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TS="$(date +%Y%m%d-%H%M%S)"
RUN_ID="${TS}-$$-${RANDOM}"
BACKUP_ROOT="${HOME}/.kde-plasma-dotfiles-backup/${RUN_ID}"
# Avoid collisions between simultaneous/rapid runs.
while [[ -e "$BACKUP_ROOT" ]]; do
  RUN_ID="${TS}-$$-${RANDOM}-${RANDOM}"
  BACKUP_ROOT="${HOME}/.kde-plasma-dotfiles-backup/${RUN_ID}"
done
MANIFEST="${BACKUP_ROOT}/manifest.tsv"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

log() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

detect_distro() {
  local id="unknown" like=""
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    id="${ID:-unknown}"
    like="${ID_LIKE:-}"
  fi
  case "$id" in
    arch|manjaro|endeavouros|cachyos) echo "arch" ;;
    debian|ubuntu|linuxmint|pop) echo "debian" ;;
    fedora) echo "fedora" ;;
    *)
      if [[ "$like" == *arch* ]]; then echo "arch"
      elif [[ "$like" == *debian* || "$like" == *ubuntu* ]]; then echo "debian"
      elif [[ "$like" == *fedora* || "$like" == *rhel* ]]; then echo "fedora"
      else echo "unknown:$id"; fi
      ;;
  esac
}

DISTRO="$(detect_distro)"

pkg_hint() {
  case "$DISTRO" in
    arch)        printf '  Arch:   sudo pacman -S --needed %s\n' "$1" ;;
    debian)      printf '  Debian: sudo apt install %s\n' "$2" ;;
    fedora)      printf '  Fedora: sudo dnf install %s\n' "$3" ;;
    *)           printf '  Arch:   sudo pacman -S --needed %s\n  Debian: sudo apt install %s\n  Fedora: sudo dnf install %s\n' "$1" "$2" "$3" ;;
  esac
}

detect_env() {
  local de="${XDG_CURRENT_DESKTOP:-}" session="${XDG_SESSION_TYPE:-}"
  log "Entorno: XDG_CURRENT_DESKTOP=${de:-?} XDG_SESSION_TYPE=${session:-?}"
  if [[ "${de,,}" != *kde* && "${de,,}" != *plasma* ]]; then
    warn "No se detectó KDE/Plasma en XDG_CURRENT_DESKTOP. Este repo está dirigido a KDE Plasma 6."
  fi
  case "${session,,}" in
    wayland|x11) log "Sesión gráfica: $session" ;;
    *)           warn "Tipo de sesión no detectado como wayland/x11 (${session:-vacío})." ;;
  esac
  if have plasmashell; then
    local pv
    pv="$(plasmashell --version 2>/dev/null | head -n1 || true)"
    [[ -n "$pv" ]] && log "Plasma: $pv"
    if [[ -n "$pv" ]] && [[ "$pv" != *" 6."* && "$pv" != *"6."* ]]; then
      warn "Se detectó una versión de Plasma distinta de 6. Revisa compatibilidad."
    fi
  else
    warn "plasmashell no encontrado en PATH."
  fi
}

COUNT_BACKUP=0
COUNT_INSTALL=0
COUNT_SKIP=0
MISSING_DEPS=0
MANIFEST_READY=0

manifest_init() {
  mkdir -p "$BACKUP_ROOT"
  printf 'timestamp\taction\tcomponent\tpath\tpreexisted\tbackup\toriginal\tnew\tnote\n' > "$MANIFEST"
  MANIFEST_READY=1
  manifest_record "run-start" "installer" "$BACKUP_ROOT" "n/a" "" "" "$RUN_ID" "run_id=$RUN_ID"
}

manifest_escape() {
  # Escape tabs/newlines/backslashes for TSV-safe manifest fields.
  local v="${1-}"
  v=${v//\\/\\\\}
  v=${v//$'\t'/\\t}
  v=${v//$'\n'/\\n}
  v=${v//$'\r'/\\r}
  printf '%s' "$v"
}

manifest_record() {
  # action component path preexisted backup original new note
  local action="$1" component="$2" path="$3" preexisted="$4" backup="$5" original="$6" newv="$7" note="${8:-}"
  if [[ $MANIFEST_READY -eq 1 ]]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$(manifest_escape "$(date -Iseconds)")" \
      "$(manifest_escape "$action")" \
      "$(manifest_escape "$component")" \
      "$(manifest_escape "$path")" \
      "$(manifest_escape "$preexisted")" \
      "$(manifest_escape "$backup")" \
      "$(manifest_escape "$original")" \
      "$(manifest_escape "$newv")" \
      "$(manifest_escape "$note")" >> "$MANIFEST"
  fi
}

backup_file() {
  local target="$1" component="${2:-general}"
  if [[ -e "$target" || -L "$target" ]]; then
    local rel="${target#$HOME/}"
    local dest="$BACKUP_ROOT/$rel"
    mkdir -p "$(dirname "$dest")"
    if [[ -e "$dest" || -L "$dest" ]]; then
      # Evitar sobrescribir backup existente (preserva el primer/original backup de la ejecución).
      log "Backup existente, se conserva: $dest"
      manifest_record "backup-exists" "$component" "$target" "yes" "$dest" "" "" "backup ya existía; no se sobrescribe"
      return 0
    fi
    cp -a "$target" "$dest"
    log "Backup: $target -> $dest"
    manifest_record "backup" "$component" "$target" "yes" "$dest" "" "" "backup previo"
    COUNT_BACKUP=$((COUNT_BACKUP+1))
    return 0
  else
    manifest_record "skip-backup" "$component" "$target" "no" "" "" "" "target did not exist"
    return 1
  fi
}

install_file() {
  local src="$1" dest="$2" component="${3:-general}"
  local pre="no"
  [[ -e "$dest" || -L "$dest" ]] && pre="yes"
  backup_file "$dest" "$component" || true
  mkdir -p "$(dirname "$dest")"
  cp -p "$src" "$dest"
  manifest_record "install-file" "$component" "$dest" "$pre" "" "" "$src" "from $src"
  COUNT_INSTALL=$((COUNT_INSTALL+1))
}

install_file_expand_home() {
  local src="$1" dest="$2" component="${3:-general}"
  local pre="no"
  [[ -e "$dest" || -L "$dest" ]] && pre="yes"
  backup_file "$dest" "$component" || true
  mkdir -p "$(dirname "$dest")"
  sed "s|\$HOME|$HOME|g" "$src" > "$dest"
  manifest_record "install-file-expand-home" "$component" "$dest" "$pre" "" "" "$src(expanded)" "from $src"
  COUNT_INSTALL=$((COUNT_INSTALL+1))
}

copy_dir_contents() {
  local src="$1" dest="$2" component="${3:-general}"
  mkdir -p "$dest"
  local found=0
  # Per-file traceability: back up preexisting destination files before overwriting.
  while IFS= read -r -d '' sfile; do
    local rel="${sfile#$src/}"
    local dfile="$dest/$rel"
    mkdir -p "$(dirname "$dfile")"
    local pre="no"
    if [[ -e "$dfile" || -L "$dfile" ]]; then
      pre="yes"
      backup_file "$dfile" "$component" || true
    else
      manifest_record "skip-backup" "$component" "$dfile" "no" "" "" "" "destination did not exist before copy"
    fi
    cp -a "$sfile" "$dfile"
    manifest_record "copy-file" "$component" "$dfile" "$pre" "$BACKUP_ROOT/${dfile#$HOME/}" "" "$sfile" "copied from $sfile"
    found=1
  done < <(find "$src" \( -type f -o -type l \) -print0)

  if [[ $found -eq 1 ]]; then
    COUNT_INSTALL=$((COUNT_INSTALL+1))
    log "Copiado contenido: $src -> $dest"
  else
    COUNT_SKIP=$((COUNT_SKIP+1))
    warn "Sin contenido para copiar: $src"
  fi
}

check_dep() {
  local cmd="$1" label="$2" arch="$3" deb="$4" fed="$5"
  if have "$cmd"; then
    log "  [ok] $label ($cmd)"
    return 0
  else
    log "  [falta] $label ($cmd)"
    pkg_hint "$arch" "$deb" "$fed"
    MISSING_DEPS=1
    return 1
  fi
}

check_dep_any() {
  local label="$1" arch="$2" deb="$3" fed="$4"; shift 4
  local cmd
  for cmd in "$@"; do
    if have "$cmd"; then
      log "  [ok] $label ($cmd)"
      return 0
    fi
  done
  log "  [falta] $label ($*)"
  pkg_hint "$arch" "$deb" "$fed"
  MISSING_DEPS=1
  return 1
}

check_python_imports_picker() {
  if ! have python3; then
    log "  [falta] python3 (obligatorio para selector Python)"
    pkg_hint "python" "python3" "python3"
    return 1
  fi
  if python3 - <<'PY' >/dev/null 2>&1
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('GdkPixbuf', '2.0')
gi.require_version('GtkLayerShell', '0.1')
from gi.repository import Gtk, GdkPixbuf, GtkLayerShell
import cairo
PY
  then
    log "  [ok] imports Python selector (gi/Gtk/GdkPixbuf/GtkLayerShell/cairo)"
    return 0
  else
    log "  [falta] imports Python selector (gi/Gtk/GdkPixbuf/GtkLayerShell/cairo) - verificación real falló"
    pkg_hint "python-gobject python-cairo gtk-layer-shell" "python3-gi python3-cairo gir1.2-gtk-layer-shell-0.1" "python3-gobject python3-cairo gtk-layer-shell"
    log "  (nombres de paquetes candidatos; verificar en tu distro)"
    return 1
  fi
}

check_picker_mandatory() {
  local ok=0
  log "Dependencias OBLIGATORIAS (selector Python opcional - abrir/cerrar UI):"
  check_dep python3 "python3" "python" "python3" "python3" || ok=1
  if ! check_python_imports_picker; then ok=1; MISSING_DEPS=1; fi
  if have sqlite3; then log "  [ok] sqlite3"; else log "  [falta] sqlite3 (necesario para consultar BD de Waywallen/mostrar fondos)"; pkg_hint "sqlite" "sqlite3" "sqlite"; ok=1; MISSING_DEPS=1; fi
  if have qdbus6 || have qdbus-qt6 || have qdbus; then log "  [ok] qdbus (qdbus6/qdbus-qt6/qdbus)"; else log "  [falta] qdbus (qdbus6/qdbus-qt6/qdbus)"; pkg_hint "qt6-tools" "qt6-tools-dev-tools" "qt6-qttools"; ok=1; MISSING_DEPS=1; fi
  for f in "$REPO_DIR/scripts/wallpaper_picker.sh" "$REPO_DIR/scripts/wallpaper_picker.py"; do
    if [[ -f "$f" ]]; then log "  [ok] script repo: $(basename "$f")"; else log "  [falta] script repo: $f"; ok=1; fi
  done
  if [[ -f "$REPO_DIR/desktop/net.local.wallpaper_picker.sh.desktop" ]]; then log "  [ok] plantilla desktop en repo"; else log "  [falta] desktop/net.local.wallpaper_picker.sh.desktop en repo"; ok=1; fi
  return $ok
}

check_picker_optional() {
  log "Dependencias OPCIONALES / funcionalidad limitada si faltan:"
  log "  (Waywallen/MaterialYou/Rofi - no bloquean abrir/cerrar el selector, pero sí funciones)"
  if have flatpak; then log "  [ok] flatpak"; else log "  [falta opcional] flatpak (Waywallen)"; pkg_hint "flatpak" "flatpak" "flatpak"; fi
  if have flatpak && flatpak info org.waywallen.waywallen >/dev/null 2>&1; then log "  [ok] org.waywallen.waywallen (flatpak)"; else log "  [aviso opcional] org.waywallen.waywallen no instalado (candidato: flatpak install flathub org.waywallen.waywallen)"; fi
  if [[ -f "$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db" ]]; then log "  [ok] BD Waywallen encontrada"; else log "  [aviso] BD Waywallen no encontrada: el selector puede abrir pero no listar/aplicar fondos Waywallen"; fi
  if have magick || have convert; then log "  [ok] ImageMagick"; else log "  [falta opcional] ImageMagick (MaterialYou)"; pkg_hint "imagemagick" "imagemagick" "ImageMagick"; fi
  if have kde-material-you-colors; then log "  [ok] kde-material-you-colors"; else log "  [falta opcional] kde-material-you-colors (AUR/pip candidato)"; fi
  if have rofi; then log "  [ok] rofi"; else log "  [falta opcional] rofi"; pkg_hint "rofi" "rofi" "rofi"; fi
}

list_deps() {
  cat <<'LISTEOF'
Dependencias del repositorio kde-plasma-dotfiles (solo informe, no instala).
Nombres de paquetes: CANDIDATOS por distro (verificar con tu gestor de paquetes).

=== OBLIGATORIAS (selector Python opcional: abrir/cerrar) ===
- python3
- PyGObject + GTK3 + GtkLayerShell + cairo (imports reales requeridos)
- sqlite3 (consulta BD Waywallen / mostrar fondos)
- qdbus6/qdbus-qt6/qdbus (aplicación/verificación Plasma)
- wallpaper_picker.sh + wallpaper_picker.py en ~/.local/bin
- net.local.wallpaper_picker.sh.desktop + binding KDE

=== OPCIONALES (funcionalidad limitada si faltan) ===
- flatpak + org.waywallen.waywallen (flujo Waywallen/watcher y BD)
- BD/config Waywallen en ~/.var/app/org.waywallen.waywallen/...
- ImageMagick (magick/convert) + kde-material-you-colors (colores Material You)
- rofi, ffmpeg, busctl (picker rofi/power-menu)
- kitty, zsh, powerlevel10k, fzf, lsd, bat/batcat, gtklock, temas/iconos/fuentes

=== Candidatos de paquetes (VERIFICAR antes de instalar) ===
Arch: python-gobject python-cairo gtk-layer-shell sqlite qt6-tools flatpak imagemagick rofi kitty zsh fzf
Debian/Ubuntu: python3-gi python3-cairo gir1.2-gtk-layer-shell-0.1 sqlite3 qt6-tools-dev-tools flatpak imagemagick rofi kitty zsh fzf
Fedora: python3-gobject python3-cairo gtk-layer-shell sqlite qt6-qttools flatpak ImageMagick rofi kitty zsh fzf
Waywallen: flatpak install flathub org.waywallen.waywallen
kde-material-you-colors: AUR/pip (candidato)
LISTEOF
}

check_deps() {
  log "=== Comprobando dependencias ==="
  MISSING_DEPS=0
  detect_env
  echo
  check_picker_mandatory || true
  echo
  check_picker_optional || true
  echo
  log "Comprobación adicional (Kitty/Zsh):"
  check_dep kitty "Kitty terminal" "kitty" "kitty" "kitty" || true
  check_dep zsh "zsh" "zsh" "zsh" "zsh" || true
  log ""
  log "=== Fin de comprobación ==="
  if [[ $MISSING_DEPS -eq 1 ]]; then
    warn "Faltan dependencias obligatorias para el selector Python. NO se debe aplicar el atajo Ctrl+Meta hasta resolverlas."
  else
    log "Dependencias obligatorias detectadas (verificación local). Si faltan opcionales, algunas funciones estarán limitadas."
  fi
}

plan_deps() {
  log "=== Plan de instalación de dependencias (SOLO PLAN, NO INSTALA) ==="
  log "Distro detectada: $DISTRO"
  detect_env
  log ""
  log "GRUPO 1 (OPCIONAL selector Python): python3, PyGObject/GTK/GtkLayerShell/cairo, sqlite3, qdbus"
  log "  Arch candidato: sudo pacman -S --needed python python-gobject python-cairo gtk-layer-shell sqlite qt6-tools"
  log "  Debian/Ubuntu candidato: sudo apt install python3 python3-gi python3-cairo gir1.2-gtk-layer-shell-0.1 sqlite3 qt6-tools-dev-tools"
  log "  Fedora candidato: sudo dnf install python3 python3-gobject python3-cairo gtk-layer-shell sqlite qt6-qttools"
  log ""
  log "GRUPO 2 (OPCIONAL Waywallen): flatpak + Flathub + org.waywallen.waywallen"
  log "  sudo pacman -S --needed flatpak   (o apt/dnf)"
  log "  flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo"
  log "  flatpak install flathub org.waywallen.waywallen"
  log ""
  log "GRUPO 3 (OPCIONAL MaterialYou): ImageMagick + kde-material-you-colors"
  log "  ImageMagick: imagemagick/ImageMagick según distro"
  log "  kde-material-you-colors: AUR o python3 -m pip install --user kde-material-you-colors (candidato)"
  log ""
  log "GRUPO 4 (OPCIONAL rofi/ffmpeg): rofi ffmpeg"
  log ""
  log "NOTA: Este modo SOLO muestra el plan. NO instala nada. NO usa sudo."
  log "Los nombres de paquetes son candidatos: verificar en tu distro."
  log "Si una dependencia no puede instalarse, NO se aplicará un atajo no funcional."
  echo ""
  read -r -p "¿Confirmas que has revisado este plan? (no instala nada) [s/N]: " ans || true
  if [[ "$ans" =~ ^[sS]$ ]]; then
    log "Plan revisado por el usuario (solo confirmación informativa). Ningún paquete fue instalado."
  else
    log "No confirmado. Ningún paquete fue instalado."
  fi
}

# ---------------------------------------------------------------- safe kglobalshortcutsrc merge
merge_kglobalshortcutsrc() {
  local src="$1" dest="$2"
  local component="plasma-shortcuts"
  # Decisión funcional:
  # - Ctrl+Meta ejecuta select_wallpaper.sh (flujo original Waywallen). No depende de DO_PICKER.
  # - Ctrl+Enter abre Kitty (no se toca).
  # - khotkeysrc se deja intacto.
  # - Merge mínimo: solo keys gestionadas del proyecto.
  if [[ ! -e "$dest" ]]; then
    install_file "$src" "$dest" "$component"
    return 0
  fi
  backup_file "$dest" "$component"
  if have python3; then
    python3 - "$src" "$dest" "$MANIFEST" "$component" <<'PY'
import sys, re
from datetime import datetime
src, dest, manifest, component = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
src_text = open(src).read()
dest_text = open(dest).read()

def parse_sections(text):
    sections = {}
    order = []
    cur = None
    buf = []
    for line in text.splitlines(keepends=True):
        m = re.match(r'^\[(.+)\]\s*$', line)
        if m:
            if cur is not None:
                sections[cur] = ''.join(buf)
            cur = m.group(1); order.append(cur); buf = [line]
        else:
            if cur is None:
                cur = '__PRE__'; order.append(cur); buf = [line]
            else:
                buf.append(line)
    if cur is not None:
        sections[cur] = ''.join(buf)
    return order, sections

def get_key(block, key):
    m = re.search(r'^' + re.escape(key) + r'=(.*)$', block, re.M)
    return m.group(1) if m else None

def set_key(block, key, value):
    pat = r'^' + re.escape(key) + r'=.*$'
    if re.search(pat, block, re.M):
        return re.sub(pat, key + '=' + value, block, flags=re.M)
    if not block.endswith('\n'):
        block += '\n'
    return block + key + '=' + value + '\n'

def esc(v):
    # Escape TSV-unsafe chars for manifest fields
    if v is None:
        return ''
    return str(v).replace('\\', '\\\\').replace('\t', '\\t').replace('\n', '\\n').replace('\r', '\\r')

s_order, s_sec = parse_sections(src_text)
d_order, d_sec = parse_sections(dest_text)
changes = []

# Managed keys only (minimal merge). Do NOT touch Ctrl+Enter/kitty or unrelated settings.
managed = [
    ('services', "'Selector de fondos (Rofi + Waywallen)'"),
    ('services][net.local.wallpaper_picker.sh.desktop', '_launch'),
]

for sec_name, key in managed:
    src_block = s_sec.get(sec_name, '')
    src_val = get_key(src_block, key)
    if src_val is None:
        continue
    dst_block = d_sec.get(sec_name, '')
    orig = get_key(dst_block, key)
    newv = src_val
    if orig != newv:
        if dst_block == '':
            # Section missing in dest: add only this managed section/key from src.
            if sec_name in s_sec:
                dst_block = s_sec[sec_name]
            else:
                dst_block = '[' + sec_name + ']\n' + key + '=' + newv + '\n'
        else:
            dst_block = set_key(dst_block, key, newv)
        d_sec[sec_name] = dst_block
        if sec_name not in d_order:
            d_order.append(sec_name)
        changes.append((sec_name, key, orig, newv))

ts = datetime.now().astimezone().isoformat(timespec='seconds')
with open(manifest, 'a') as mf:
    for sec, k, origv, newv in changes:
        pre = 'yes' if origv is not None else 'no'
        mf.write('\t'.join([ts, 'set-shortcut', component, dest+':['+sec+'].'+k, pre, '', esc(origv), esc(newv), 'merge minimo']) + '\n')

open(dest, 'w').write(''.join(d_sec.get(n, '') for n in d_order))
print('merged')
PY
    log "kglobalshortcutsrc: fusion mínima aplicada (backup creado)."
  else
    warn "python3 no disponible; no se aplica merge automático de kglobalshortcutsrc para evitar sobrescritura insegura."
    warn "Se conserva el archivo existente sin cambios. Revisa manualmente el atajo Ctrl+Meta -> select_wallpaper.sh."
    manifest_record "skip" "$component" "$dest" "yes" "" "" "" "python3 missing; skipped unsafe merge; existing file preserved"
  fi
}

merge_khotkeysrc() {
  local src="$1" dest="$2"
  local component="plasma-shortcuts"
  # Decisión funcional: khotkeysrc se deja intacto. No se modifica si ya existe.
  if [[ -e "$dest" || -L "$dest" ]]; then
    log "khotkeysrc: existe en destino; se deja intacto (sin modificaciones)."
    manifest_record "skip" "$component" "$dest" "yes" "" "" "" "khotkeysrc intacto por decision funcional"
    return 0
  fi
  install_file "$src" "$dest" "$component"
}

# ---------------------------------------------------------------- .desktop install (portable)
install_picker_desktop() {
  local template="$REPO_DIR/desktop/net.local.wallpaper_picker.sh.desktop"
  local dest="$DATA_HOME/applications/net.local.wallpaper_picker.sh.desktop"
  local component="picker"
  if [[ ! -f "$template" ]]; then
    warn "Falta plantilla desktop en repo: $template"
    return 1
  fi
  local pre="no"
  [[ -e "$dest" || -L "$dest" ]] && pre="yes"
  local orig_exec=""
  if [[ -f "$dest" ]]; then
    orig_exec=$(grep -m1 '^Exec=' "$dest" 2>/dev/null || true)
  fi
  backup_file "$dest" "$component" || true
  mkdir -p "$(dirname "$dest")"
  # Adjustment 1: KDE may not inherit terminal PATH. Generate final .desktop with absolute path
  # for the current user, but NEVER store that path in the repo.
  local exec_path="$HOME/.local/bin/wallpaper_picker.sh"
  sed "s|^Exec=.*$|Exec=${exec_path}|" "$template" > "$dest"
  chmod 644 "$dest"
  manifest_record "install-desktop" "$component" "$dest" "$pre" "" "${orig_exec:-"(none)"}" "Exec=${exec_path}" "generated from template; no personal path stored in repo"
  COUNT_INSTALL=$((COUNT_INSTALL+1))
  log "Desktop instalado: $dest (Exec=${exec_path})"
  if ! command -v wallpaper_picker.sh >/dev/null 2>&1; then
    warn "wallpaper_picker.sh no está en PATH actual. El .desktop usa ruta absoluta para evitar dependencia de PATH."
  fi
}

# ---------------------------------------------------------------- components
install_plasma() {
  log "== Plasma/KDE =="
  check_dep plasmashell "Plasma shell (Plasma 6)" "plasma-desktop" "plasma-desktop" "plasma-workspace" || true
  mkdir -p "$CONFIG_HOME"
  local f name
  for f in "$REPO_DIR"/plasma/*; do
    name="$(basename "$f")"
    case "$name" in
      kglobalshortcutsrc) merge_kglobalshortcutsrc "$f" "$CONFIG_HOME/$name" "$APPLY_PICKER_SHORTCUT" ;;
      khotkeysrc) merge_khotkeysrc "$f" "$CONFIG_HOME/$name" ;;
      plasmarc|plasma-org.kde.plasma.desktop-appletsrc) install_file_expand_home "$f" "$CONFIG_HOME/$name" ;;
      *) install_file "$f" "$CONFIG_HOME/$name" ;;
    esac
  done
  install_file "$REPO_DIR/konsole/konsolerc" "$CONFIG_HOME/konsolerc"
  mkdir -p "$DATA_HOME/konsole"
  for f in "$REPO_DIR"/konsole/Profile\ 1.profile "$REPO_DIR"/konsole/MaterialYou.colorscheme "$REPO_DIR"/konsole/MaterialYouAlt.colorscheme; do
    install_file "$f" "$DATA_HOME/konsole/$(basename "$f")"
  done
  log "Plasma/KDE instalado."
}

install_kitty() { log "== Kitty =="; check_dep kitty "Kitty terminal" "kitty" "kitty" "kitty" || true; mkdir -p "$CONFIG_HOME/kitty"; for f in "$REPO_DIR"/kitty/*; do install_file "$f" "$CONFIG_HOME/kitty/$(basename "$f")"; done; log "Kitty instalado (atajo Ctrl+Return/Enter via kglobalshortcutsrc de Plasma)."; }
install_zsh() { log "== Zsh + Powerlevel10k =="; check_dep zsh "zsh" "zsh" "zsh" "zsh" || true; install_file "$REPO_DIR/shell/.zshrc" "$HOME/.zshrc"; install_file "$REPO_DIR/shell/.p10k.zsh" "$HOME/.p10k.zsh"; log "Zsh instalado."; }
install_bash() { log "== Bash =="; install_file "$REPO_DIR/shell/.bashrc" "$HOME/.bashrc"; log "Bash instalado."; }
install_gtk() {
  log "== GTK / Xresources =="
  log "  [info] Temas/fuentes/cursor: Adwaita, Papirus, Cantarell, Bibata-Modern-Ice (candidatos; verificar)."
  install_file "$REPO_DIR/shell/.Xresources" "$HOME/.Xresources"
  install_file "$REPO_DIR/gtk-legacy/.gtkrc-2.0" "$HOME/.gtkrc-2.0"
  install_file "$REPO_DIR/gtk-legacy/gtkrc" "$CONFIG_HOME/gtkrc"
  install_file "$REPO_DIR/gtk-legacy/gtkrc-2.0" "$CONFIG_HOME/gtkrc-2.0"
  mkdir -p "$CONFIG_HOME/gtk-3.0"
  for f in "$REPO_DIR"/gtk-3.0/*; do name="$(basename "$f")"; case "$name" in bookmarks) install_file_expand_home "$f" "$CONFIG_HOME/gtk-3.0/$name" ;; *) install_file "$f" "$CONFIG_HOME/gtk-3.0/$name" ;; esac; done
  log "GTK/Xresources instalado."
}
install_themes() { log "== Temas =="; if [[ ! -d "$REPO_DIR/themes" ]]; then warn "No existe $REPO_DIR/themes (puede estar fuera del main repo)."; return; fi; copy_dir_contents "$REPO_DIR/themes" "$HOME/.themes"; log "Temas instalados en ~/.themes."; }
install_icons() { log "== Iconos =="; if [[ ! -d "$REPO_DIR/icons" ]]; then warn "No existe $REPO_DIR/icons (puede estar fuera del main repo)."; return; fi; copy_dir_contents "$REPO_DIR/icons" "$HOME/.icons"; log "Iconos instalados en ~/.icons."; }
install_wallpapers() { log "== Wallpapers =="; if [[ ! -d "$REPO_DIR/wallpapers" ]]; then warn "No existe $REPO_DIR/wallpapers (puede estar fuera del main repo)."; return; fi; mkdir -p "$HOME/wallpapers"; copy_dir_contents "$REPO_DIR/wallpapers/fondos" "$HOME/wallpapers/fondos"; copy_dir_contents "$REPO_DIR/wallpapers/themes" "$HOME/wallpapers/themes"; log "Wallpapers instalados en ~/wallpapers."; }
install_scripts() {
  log "== Scripts =="
  check_picker_optional || true
  mkdir -p "$HOME/.local/bin"
  for f in "$REPO_DIR"/scripts/*; do
    install_file "$f" "$HOME/.local/bin/$(basename "$f")"
    chmod +x "$HOME/.local/bin/$(basename "$f")"
  done
  log "Scripts instalados en ~/.local/bin."
}
install_picker() {
  log "== Selector Python (componente opcional) =="
  local mandatory_ok=1
  if ! check_picker_mandatory; then mandatory_ok=0; fi
  echo
  check_picker_optional || true
  echo
  if [[ $mandatory_ok -ne 1 ]]; then
    warn "Faltan dependencias OBLIGATORIAS del selector Python. No se instalan scripts/desktop del picker para evitar un componente no funcional."
    warn "Instala/activa las dependencias faltantes y vuelve a ejecutar --install-picker."
    manifest_record "skip" "picker" "picker" "n/a" "" "" "" "deps obligatorias faltantes; picker no instalado"
    return 1
  fi
  # install scripts first
  mkdir -p "$HOME/.local/bin"
  for f in "$REPO_DIR"/scripts/wallpaper_picker.sh "$REPO_DIR"/scripts/wallpaper_picker.py; do
    install_file "$f" "$HOME/.local/bin/$(basename "$f")" "picker"
    chmod +x "$HOME/.local/bin/$(basename "$f")"
  done
  # install desktop (generated with absolute Exec path for KDE reliability)
  install_picker_desktop || return 1
  log "Selector Python instalado (componente opcional). El atajo principal Ctrl+Meta sigue asociado a select_wallpaper.sh."
}
install_gtklock() { log "== GTKLock (opcional) =="; check_dep gtklock "gtklock" "gtklock" "gtklock" "gtklock" || true; mkdir -p "$CONFIG_HOME/gtklock" "$CONFIG_HOME/systemd/user"; for f in "$REPO_DIR"/gtklock/*; do install_file "$f" "$CONFIG_HOME/gtklock/$(basename "$f")"; done; install_file "$REPO_DIR/systemd/gtklock.service" "$CONFIG_HOME/systemd/user/gtklock.service"; log "GTKLock instalado (servicio copiado; no habilitado automáticamente)."; }
install_hardware() { log "== Hardware (opcional) =="; warn "Configuración específica de hardware/monitores del origen. NO recomendada en otra máquina."; for f in "$REPO_DIR"/hardware/*; do install_file "$f" "$CONFIG_HOME/$(basename "$f")"; done; log "Hardware instalado."; }
install_locale() { log "== Locale (opcional) =="; warn "Configuración de zona horaria/locale del origen."; install_file "$REPO_DIR/locale/ktimezonedrc" "$CONFIG_HOME/ktimezonedrc"; log "Locale instalado."; }
install_waywallen() { log "== Waywallen (externo opcional) =="; check_picker_optional || true; log "Waywallen no se instala automáticamente (dependencia externa Flatpak)."; }

usage() { cat <<USAGE
Uso: ./install.sh [opciones]
Por defecto (sin opciones): instala componentes seguros (sin hardware/locale).
  --interactive, -i  Menú interactivo para elegir componentes
  --list-deps        Mostrar dependencias (obligatorias/opcionales)
  --check-deps       Comprobar dependencias (verificación real donde aplica)
  --plan-deps        Mostrar plan de instalación de dependencias (NO instala)
  --install-deps     Alias temporal de --plan-deps (NO instala)
  --install-picker   Instalar selector Python opcional (NO cambia el atajo Ctrl+Meta)
  --all              Todo excepto hardware/locale (default seguro)
  --full             Todo incluyendo hardware y locale (NO recomendado)
  --plasma --kitty --zsh --bash --gtk --themes --icons --wallpapers --scripts --gtklock
  --hardware --locale --waywallen
  --list             Listar componentes
  -h, --help         Ayuda
USAGE
}
list_components() { cat <<EOF
plasma, picker(selector Python opcional), kitty, zsh, bash, gtk, themes, icons, wallpapers, scripts, gtklock(opcional), hardware(opcional), locale(opcional), waywallen(check externo)
EOF
}

DO_PLASMA=0 DO_PICKER=0 DO_KITTY=0 DO_ZSH=0 DO_BASH=0 DO_GTK=0 DO_THEMES=0 DO_ICONS=0 DO_WALLPAPERS=0 DO_SCRIPTS=0 DO_GTKLOCK=0 DO_HARDWARE=0 DO_LOCALE=0 DO_WAYWALLEN=0
INTERACTIVE=0

if [[ $# -eq 0 ]]; then
  DO_PLASMA=1; DO_PICKER=0; DO_KITTY=1; DO_ZSH=1; DO_BASH=1; DO_GTK=1; DO_THEMES=1; DO_ICONS=1; DO_WALLPAPERS=1; DO_SCRIPTS=1
fi
for arg in "$@"; do
  case "$arg" in
    --list-deps) list_deps; exit 0 ;;
    --check-deps) check_deps; exit 0 ;;
    --plan-deps) plan_deps; exit 0 ;;
    --install-deps) warn "--install-deps es un alias temporal; usa --plan-deps. Este modo NO instala paquetes."; plan_deps; exit 0 ;;
    --install-picker) DO_PICKER=1 ;;
    --interactive|-i) INTERACTIVE=1 ;;
    --all) DO_PLASMA=1; DO_PICKER=1; DO_KITTY=1; DO_ZSH=1; DO_BASH=1; DO_GTK=1; DO_THEMES=1; DO_ICONS=1; DO_WALLPAPERS=1; DO_SCRIPTS=1; DO_GTKLOCK=1 ;;
    --full) DO_PLASMA=1; DO_PICKER=1; DO_KITTY=1; DO_ZSH=1; DO_BASH=1; DO_GTK=1; DO_THEMES=1; DO_ICONS=1; DO_WALLPAPERS=1; DO_SCRIPTS=1; DO_GTKLOCK=1; DO_HARDWARE=1; DO_LOCALE=1 ;;
    --plasma) DO_PLASMA=1 ;; --picker) DO_PICKER=1 ;; --kitty) DO_KITTY=1 ;; --zsh) DO_ZSH=1 ;; --bash) DO_BASH=1 ;; --gtk) DO_GTK=1 ;;
    --themes) DO_THEMES=1 ;; --icons) DO_ICONS=1 ;; --wallpapers) DO_WALLPAPERS=1 ;; --scripts) DO_SCRIPTS=1 ;;
    --gtklock) DO_GTKLOCK=1 ;; --hardware) DO_HARDWARE=1 ;; --locale) DO_LOCALE=1 ;; --waywallen) DO_WAYWALLEN=1 ;;
    --list) list_components; exit 0 ;; -h|--help) usage; exit 0 ;;
    *) echo "Opción desconocida: $arg" >&2; usage; exit 2 ;;
  esac
done

if [[ $INTERACTIVE -eq 1 ]]; then
  DO_PLASMA=0; DO_PICKER=0; DO_KITTY=0; DO_ZSH=0; DO_BASH=0; DO_GTK=0; DO_THEMES=0; DO_ICONS=0; DO_WALLPAPERS=0; DO_SCRIPTS=0; DO_GTKLOCK=0; DO_HARDWARE=0; DO_LOCALE=0; DO_WAYWALLEN=0
  log "Modo interactivo: selecciona componentes (hardware/locale desaconsejados)."
  ask_yes_no() { local prompt="$1" default="${2:-n}" ans; if [[ "$default" == "y" ]]; then read -r -p "$prompt [S/n]: " ans || true; [[ -z "$ans" || "$ans" =~ ^[sSyY]$ ]]; else read -r -p "$prompt [s/N]: " ans || true; [[ "$ans" =~ ^[sSyY]$ ]]; fi; }
  ask_yes_no "Instalar Plasma/KDE (configs)?" y && DO_PLASMA=1
  ask_yes_no "Instalar selector Python opcional (no cambia Ctrl+Meta)?" n && DO_PICKER=1
  ask_yes_no "Instalar Kitty?" y && DO_KITTY=1
  ask_yes_no "Instalar Zsh + Powerlevel10k?" y && DO_ZSH=1
  ask_yes_no "Instalar Bash?" y && DO_BASH=1
  ask_yes_no "Instalar GTK/Xresources?" y && DO_GTK=1
  ask_yes_no "Instalar temas?" y && DO_THEMES=1
  ask_yes_no "Instalar iconos?" y && DO_ICONS=1
  ask_yes_no "Instalar wallpapers?" y && DO_WALLPAPERS=1
  ask_yes_no "Instalar scripts?" y && DO_SCRIPTS=1
  ask_yes_no "Instalar GTKLock (opcional)?" n && DO_GTKLOCK=1
  ask_yes_no "Instalar hardware (NO recomendado)?" n && DO_HARDWARE=1
  ask_yes_no "Instalar locale (NO recomendado)?" n && DO_LOCALE=1
  ask_yes_no "Comprobar Waywallen (externo)?" n && DO_WAYWALLEN=1
fi

log "== kde-plasma-dotfiles installer =="
log "Distro: $DISTRO"
detect_env
log "Backup/manifest: $BACKUP_ROOT"
manifest_init

if [[ $DO_PICKER -eq 1 ]]; then install_picker || true; fi
[[ $DO_SCRIPTS -eq 1 ]] && install_scripts
[[ $DO_PLASMA -eq 1 ]] && install_plasma
[[ $DO_KITTY -eq 1 ]] && install_kitty
[[ $DO_ZSH -eq 1 ]] && install_zsh
[[ $DO_BASH -eq 1 ]] && install_bash
[[ $DO_GTK -eq 1 ]] && install_gtk
[[ $DO_THEMES -eq 1 ]] && install_themes
[[ $DO_ICONS -eq 1 ]] && install_icons
[[ $DO_WALLPAPERS -eq 1 ]] && install_wallpapers
[[ $DO_GTKLOCK -eq 1 ]] && install_gtklock
[[ $DO_HARDWARE -eq 1 ]] && install_hardware
[[ $DO_LOCALE -eq 1 ]] && install_locale
[[ $DO_WAYWALLEN -eq 1 ]] && install_waywallen

log ""
log "========== RESUMEN =========="
log "Distro: $DISTRO"
log "Backup: $BACKUP_ROOT"
log "Manifest: $MANIFEST"
log "Archivos respaldados: $COUNT_BACKUP"
log "Archivos/operaciones de instalación: $COUNT_INSTALL"
log "Elementos omitidos: $COUNT_SKIP"
if [[ $MISSING_DEPS -eq 1 ]]; then
  warn "Hubo dependencias faltantes. No se instalaron paquetes automáticamente."
fi
# Ctrl+Meta se mantiene asociado a select_wallpaper.sh por decisión funcional.
log "No se instalaron paquetes automáticamente. No se usó sudo."
log "============================="
