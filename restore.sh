#!/usr/bin/env bash
set -euo pipefail

BACKUP_BASE="${HOME}/.kde-plasma-dotfiles-backup"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TS="$(date +%Y%m%d-%H%M%S)"
RUN_ID="${TS}-$$-${RANDOM}"
SAFETY_BACKUP_ROOT="${BACKUP_BASE}/restore-safety-${RUN_ID}"

log(){ printf '%s\n' "$*"; }
warn(){ printf 'WARN: %s\n' "$*" >&2; }
die(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
Uso: ./restore.sh [opciones] [backup_dir]

Restaura/deshace cambios registrados en manifest.tsv (modo seguro).

Opciones:
  --restore           Ejecuta la restauración real (requiere manifest válido).
  --dry-run           Solo muestra lo que haría (por defecto si no se indica --restore).
  --list              Lista backups disponibles (solo lectura).
  --backup <dir>      Usa un directorio de backup específico.
  --picker|--plasma|--kitty|--zsh|--bash|--gtk|--scripts|--gtklock|--hardware|--locale|--themes|--icons|--wallpapers
                      Filtra por componente (coincidencia exacta en manifest).
  -h, --help          Muestra esta ayuda.

Comportamiento seguro:
  - Sin --restore, el modo por defecto es --dry-run.
  - No sobrescribe/elimina archivos si no se puede verificar con certeza que no fueron modificados después de la instalación.
  - Para set-shortcut solo revierte si el valor actual coincide con "new" del manifest.
  - Antes de modificar crea backup de seguridad; si falla, no modifica.
  - Valida rutas dentro de $HOME y rechaza escapes (.., symlinks fuera de $HOME).
USAGE
}

list_components() {
  cat <<'EOF'
plasma, picker, kitty, zsh, bash, gtk, themes, icons, wallpapers, scripts, gtklock(opcional), hardware(opcional), locale(opcional)
EOF
}

have() { command -v "$1" >/dev/null 2>&1; }

# ------------------------- arg parsing -------------------------
DRY_RUN=0
RESTORE=0
LIST=0
COMPONENT=""
BACKUP_DIR_ARG=""
MODE_EXPLICIT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; MODE_EXPLICIT=1; shift ;;
    --restore) RESTORE=1; MODE_EXPLICIT=1; shift ;;
    --list) LIST=1; shift ;;
    --backup) [[ $# -ge 2 ]] || { echo "ERROR: --backup requiere ruta" >&2; exit 2; }; BACKUP_DIR_ARG="$2"; shift 2 ;;
    --picker|--plasma|--kitty|--zsh|--bash|--gtk|--scripts|--gtklock|--hardware|--locale|--themes|--icons|--wallpapers)
      COMPONENT="${1#--}"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Opción desconocida: $1" >&2; usage; exit 2 ;;
    *)
      # positional backup dir (compat)
      if [[ -z "$BACKUP_DIR_ARG" ]]; then BACKUP_DIR_ARG="$1"; shift; else echo "Argumento inesperado: $1" >&2; usage; exit 2; fi
      ;;
  esac
done

# Default seguro: si no se indicó modo explícito, dry-run
if [[ $MODE_EXPLICIT -eq 0 ]]; then
  DRY_RUN=1
fi
if [[ $RESTORE -eq 1 ]]; then
  DRY_RUN=0
fi

# ------------------------- path safety -------------------------
is_under_home() {
  local p="$1"
  [[ "$p" == "$HOME" || "$p" == "$HOME/"* ]]
}

safe_target_path() {
  # Validates and normalizes a target path that must be inside HOME.
  # Prints normalized path on success; returns 1 on rejection.
  local raw="$1"
  [[ -n "$raw" ]] || return 1
  # Reject obvious traversal components
  if [[ "$raw" == *".."* ]]; then
    return 1
  fi
  # Must be absolute after normalization context; we accept absolute or HOME-relative
  local candidate="$raw"
  if [[ "$candidate" != /* ]]; then
    candidate="$HOME/$candidate"
  fi
  # Resolve physical path when possible; use -m for missing leafs but check existing ancestors for symlink escapes
  local resolved
  resolved="$(realpath -m -- "$candidate" 2>/dev/null)" || return 1
  is_under_home "$resolved" || return 1

  # Reject symlink escapes on existing ancestor components
  local prefix="/"
  IFS='/' read -r -a parts <<< "$resolved"
  for part in "${parts[@]}"; do
    [[ -z "$part" ]] && continue
    prefix="$prefix$part"
    if [[ -L "$prefix" ]]; then
      local link_target
      link_target="$(realpath -m -- "$prefix" 2>/dev/null)" || return 1
      is_under_home "$link_target" || return 1
    fi
    prefix="$prefix/"
  done
  printf '%s\n' "$resolved"
}

validate_shortcut_path() {
  # Input: synthetic path like /home/u/.config/kglobalshortcutsrc:[section].key
  # Prints: realfile<TAB>section<TAB>key
  local raw="$1"
  [[ -n "$raw" ]] || return 1
  # Must contain ":["
  if [[ "$raw" != *":["* ]]; then
    return 1
  fi
  local file_part="${raw%%:\[*}"
  local rest="${raw#*:}"
  # rest starts with [section].key
  if [[ "$rest" != \[*\]*.* ]]; then
    # try [section]key? no, expect ].key
    :
  fi
  local section key
  section="$(printf '%s' "$rest" | sed -n 's/^\[\(.*\)\]\.\(.*\)$/\1/p')"
  key="$(printf '%s' "$rest" | sed -n 's/^\[\(.*\)\]\.\(.*\)$/\2/p')"
  [[ -n "$file_part" && -n "$section" && -n "$key" ]] || return 1
  local safe_file
  safe_file="$(safe_target_path "$file_part")" || return 1
  printf '%s\t%s\t%s\n' "$safe_file" "$section" "$key"
}

# ------------------------- backup/safety -------------------------
SAFETY_READY=0
SAFETY_MANIFEST=""

ensure_safety_root() {
  if [[ $SAFETY_READY -eq 1 ]]; then return 0; fi
  mkdir -p -- "$SAFETY_BACKUP_ROOT" 2>/dev/null || return 1
  SAFETY_MANIFEST="$SAFETY_BACKUP_ROOT/safety-manifest.tsv"
  printf 'timestamp\toperation\tcomponent\tpath\tbackup\n' > "$SAFETY_MANIFEST" 2>/dev/null || return 1
  SAFETY_READY=1
}

backup_before_modify() {
  local target="$1" component="$2" operation="$3"
  ensure_safety_root || return 1
  [[ -e "$target" || -L "$target" ]] || return 0  # nothing to backup
  local rel
  if is_under_home "$target"; then
    rel="${target#$HOME/}"
  else
    return 1
  fi
  local dest="$SAFETY_BACKUP_ROOT/$rel"
  mkdir -p -- "$(dirname "$dest")" || return 1
  if [[ -e "$dest" || -L "$dest" ]]; then
    # preserve first safety copy
    :
  else
    cp -a -- "$target" "$dest" || return 1
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -Iseconds)" "$operation" "$component" "$target" "$dest" >> "$SAFETY_MANIFEST"
  return 0
}

# ------------------------- hashing / verification -------------------------
file_sha256() {
  local f="$1"
  if have sha256sum; then
    sha256sum -- "$f" | awk '{print $1}'
    return 0
  fi
  if have python3; then
    python3 - "$f" <<'PY'
import hashlib,sys
p=sys.argv[1]
h=hashlib.sha256()
with open(p,'rb') as f:
    for chunk in iter(lambda:f.read(1024*1024), b''):
        h.update(chunk)
print(h.hexdigest())
PY
    return 0
  fi
  return 1
}

manifest_unescape_field() {
  # Unescape TSV field using python3 if available; fallback minimal sed-ish (no tabs/newlines expected in paths)
  local v="$1"
  if have python3; then
    python3 - "$v" <<'PY'
import sys
v=sys.argv[1]
out=[]; i=0
while i < len(v):
    c=v[i]
    if c=='\\' and i+1 < len(v):
        n=v[i+1]
        if n=='t': out.append('\t'); i+=2; continue
        if n=='n': out.append('\n'); i+=2; continue
        if n=='r': out.append('\r'); i+=2; continue
        if n=='\\': out.append('\\'); i+=2; continue
        out.append(c); out.append(n); i+=2; continue
    out.append(c); i+=1
print(''.join(out), end='')
PY
  else
    # best-effort fallback (no embedded tabs/newlines)
    printf '%s' "$v" | sed -e 's/\\t/\t/g' -e 's/\\n/\n/g' -e 's/\\r/\r/g' -e 's/\\\\/\\/g'
  fi
}

tsv_get() {
  # get 1-based field from a TSV line, unescaped
  local line="$1" idx="$2"
  local raw
  raw="$(printf '%s\n' "$line" | cut -f"$idx")"
  manifest_unescape_field "$raw"
}

can_verify_file_action() {
  # Returns 0 if we have a reliable fingerprint for the INSTALLED version. Otherwise 1.
  # Current manifest (9 cols) does NOT store installed content hash.
  # We intentionally do NOT trust repo source path as proof of original installed version.
  return 1
}

shortcut_current_equals_new() {
  # args: file section key expected_new
  local file="$1" section="$2" key="$3" expected_new="$4"
  if ! have python3; then
    return 2
  fi
  python3 - "$file" "$section" "$key" "$expected_new" <<'PY'
import sys, re
path, section, key, expected = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
try:
    text = open(path, encoding='utf-8', errors='replace').read()
except FileNotFoundError:
    # missing file means current does not equal expected
    sys.exit(1)
cur=None
cur_sec=None
for line in text.splitlines():
    m=re.match(r'^\[(.+)\]\s*$', line)
    if m:
        cur_sec=m.group(1)
        continue
    if cur_sec == section:
        m=re.match(r'^' + re.escape(key) + r'=(.*)$', line)
        if m:
            cur=m.group(1)
            break
if cur == expected:
    sys.exit(0)
sys.exit(1)
PY
}

revert_shortcut_row() {
  # args: mode(dry-run|restore) component path_synth preexisted original new
  local mode="$1" component="$2" path_synth="$3" preexisted="$4" original="$5" newv="$6"
  local parsed
  if ! parsed="$(validate_shortcut_path "$path_synth")"; then
    warn "set-shortcut: ruta sintética inválida o fuera de HOME: $path_synth"
    return 1
  fi
  local realfile section key
  realfile="$(printf '%s' "$parsed" | cut -f1)"
  section="$(printf '%s' "$parsed" | cut -f2)"
  key="$(printf '%s' "$parsed" | cut -f3)"

  if ! have python3; then
    warn "set-shortcut: python3 no disponible; no se puede verificar/revertir de forma segura: $realfile [$section].$key"
    return 1
  fi

  # condition 2: only revert if current == new
  local cmp_rc=0
  shortcut_current_equals_new "$realfile" "$section" "$key" "$newv" || cmp_rc=$?
  if [[ $cmp_rc -eq 2 ]]; then
    warn "set-shortcut: no se pudo verificar valor actual (python3 ausente): $realfile [$section].$key"
    return 1
  fi
  if [[ $cmp_rc -ne 0 ]]; then
    warn "set-shortcut modificado posteriormente o no coincide con manifest; se conserva: $realfile [$section].$key"
    return 1
  fi

  if [[ "$mode" == "dry-run" ]]; then
    if [[ "$preexisted" == "yes" ]]; then
      log "  [DRY-RUN] Revertir shortcut: $realfile [$section].$key -> valor original del manifest"
    else
      log "  [DRY-RUN] Revertir shortcut (eliminar clave nueva): $realfile [$section].$key"
    fi
    return 0
  fi

  # condition 3: backup before modify
  if ! backup_before_modify "$realfile" "$component" "revert-shortcut"; then
    warn "set-shortcut: no se pudo crear backup de seguridad; no se modifica: $realfile"
    return 1
  fi

  python3 - "$realfile" "$section" "$key" "$preexisted" "$original" <<'PY'
import sys, re, os, tempfile
path, section, key, preexisted, original = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
text = open(path, encoding='utf-8', errors='replace').read() if os.path.exists(path) else ''
lines = text.splitlines(keepends=True)
# parse sections
sections = {}
order = []
cur = '__PRE__'
buf = []
def flush():
    if cur is not None:
        sections.setdefault(cur, [])
        # store as text block
        pass
# build structured list
blocks = [] # (name, lines)
cur=None
cur_lines=[]
for line in lines:
    m=re.match(r'^\[(.+)\]\s*$', line)
    if m:
        if cur is not None:
            blocks.append((cur, cur_lines))
        else:
            if cur_lines:
                blocks.append(('__PRE__', cur_lines))
        cur=m.group(1); cur_lines=[line]
    else:
        if cur is None:
            # preamble
            cur='__PRE__'; cur_lines=[line]
        else:
            cur_lines.append(line)
if cur is not None:
    blocks.append((cur, cur_lines))
elif cur_lines:
    blocks.append(('__PRE__', cur_lines))

found_sec=False
changed=False
for i,(name,blines) in enumerate(blocks):
    if name != section:
        continue
    found_sec=True
    new_blines=[]
    key_found=False
    for line in blines:
        m=re.match(r'^' + re.escape(key) + r'=(.*)$', line)
        if m:
            key_found=True
            if preexisted == 'yes':
                new_blines.append(key + '=' + original + '\n')
                changed=True
            else:
                # remove key
                changed=True
                # skip line
            continue
        new_blines.append(line)
    if (not key_found) and preexisted == 'yes':
        # add key at end of section
        if new_blines and not new_blines[-1].endswith('\n'):
            new_blines[-1] = new_blines[-1] + '\n'
        new_blines.append(key + '=' + original + '\n')
        changed=True
    blocks[i]=(name,new_blines)
    break

if not found_sec:
    if preexisted == 'yes':
        block = ['['+section+']\n', key + '=' + original + '\n']
        # append
        blocks.append((section, block))
        changed=True
    else:
        # nothing to remove
        changed=False

if not changed:
    sys.exit(0)

out=''.join(''.join(bl) for _,bl in blocks)
fd, tmp = tempfile.mkstemp(prefix='.restore-shortcut-', dir=os.path.dirname(path) or '.')
os.fchmod(fd, 0o644)
with os.fdopen(fd,'w',encoding='utf-8') as f:
    f.write(out)
os.replace(tmp, path)
print('ok')
PY
  local rc=$?
  if [[ $rc -ne 0 ]]; then
    warn "set-shortcut: fallo al revertir de forma segura: $realfile [$section].$key"
    return 1
  fi
  log "Revertido shortcut: $realfile [$section].$key"
  return 0
}

# ------------------------- manifest selection -------------------------
list_backups() {
  local found=0
  if [[ ! -d "$BACKUP_BASE" ]]; then
    log "No hay directorio de backups: $BACKUP_BASE"
    return 1
  fi
  while IFS= read -r d; do
    [[ -f "$d/manifest.tsv" ]] || continue
    found=1
    printf '%s\n' "$d"
  done < <(ls -1dt "$BACKUP_BASE"/*/ 2>/dev/null || true)
  if [[ $found -eq 0 ]]; then
    log "No se encontraron backups con manifest.tsv en: $BACKUP_BASE"
    return 1
  fi
  return 0
}

select_manifest() {
  local arg="$1"
  local dir=""
  if [[ -n "$arg" ]]; then
    # accept backup dir or manifest file
    if [[ -f "$arg" ]]; then
      dir="$(dirname -- "$arg")"
    else
      dir="${arg%/}"
    fi
    local resolved
    resolved="$(realpath -m -- "$dir" 2>/dev/null)" || die "Ruta de backup inválida: $arg"
    # must be under BACKUP_BASE
    case "$resolved" in
      "$BACKUP_BASE"/*) ;;
      *) die "Backup fuera de la base permitida ($BACKUP_BASE): $resolved" ;;
    esac
    [[ -f "$resolved/manifest.tsv" ]] || die "No existe manifest.tsv en: $resolved"
    printf '%s\n' "$resolved/manifest.tsv"
    return 0
  fi

  local latest=""
  while IFS= read -r d; do
    [[ -f "$d/manifest.tsv" ]] || continue
    latest="$d/manifest.tsv"
    break
  done < <(ls -1dt "$BACKUP_BASE"/*/ 2>/dev/null || true)
  [[ -n "$latest" ]] || return 1
  printf '%s\n' "$latest"
}

# ------------------------- main -------------------------
if [[ $LIST -eq 1 ]]; then
  log "Backups disponibles (más reciente primero):"
  list_backups || exit 1
  exit 0
fi

BMANIFEST="$(select_manifest "$BACKUP_DIR_ARG" || true)"
[[ -n "$BMANIFEST" ]] || { log "No manifest"; exit 1; }
log "Manifest: $BMANIFEST"
if [[ -n "$COMPONENT" ]]; then
  log "Filtro de componente: $COMPONENT"
fi
if [[ $DRY_RUN -eq 1 ]]; then
  log "Modo: DRY-RUN (no se realizan cambios reales)"
else
  log "Modo: RESTORE (real)"
fi

# Read manifest (skip header)
mapfile -t LINES < <(tail -n +2 "$BMANIFEST" 2>/dev/null || true)

# classification for file operations
tmpdir="$(mktemp -d)"
rf="$tmpdir/restores"
rmf="$tmpdir/removals"
sf="$tmpdir/skips"
: > "$rf"; : > "$rmf"; : > "$sf"

COUNT_RESTORE=0
COUNT_REMOVE=0
COUNT_SKIP=0
COUNT_BLOCKED=0
COUNT_SHORTCUT=0
COUNT_SHORTCUT_BLOCKED=0

for line in "${LINES[@]}"; do
  [[ -z "$line" ]] && continue
  action="$(tsv_get "$line" 2)"
  comp="$(tsv_get "$line" 3)"
  path_field="$(tsv_get "$line" 4)"
  pre="$(tsv_get "$line" 5)"
  backup="$(tsv_get "$line" 6)"
  orig="$(tsv_get "$line" 7)"
  newv="$(tsv_get "$line" 8)"
  note="$(tsv_get "$line" 9)"

  # component filter (preserve existing behavior)
  if [[ -n "$COMPONENT" ]]; then
    if [[ "$comp" != "$COMPONENT" ]]; then
      continue
    fi
  fi
  if [[ -z "$comp" && -n "$COMPONENT" ]]; then
    warn "Entrada con componente vacío omitida al solicitar componente: $COMPONENT"
    COUNT_SKIP=$((COUNT_SKIP+1))
    continue
  fi

  # handle set-shortcut rows specifically (never as normal file path)
  if [[ "$action" == "set-shortcut" ]]; then
    if revert_shortcut_row "$([[ $DRY_RUN -eq 1 ]] && echo dry-run || echo restore)" "$comp" "$path_field" "$pre" "$orig" "$newv"; then
      COUNT_SHORTCUT=$((COUNT_SHORTCUT+1))
    else
      COUNT_SHORTCUT_BLOCKED=$((COUNT_SHORTCUT_BLOCKED+1))
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    fi
    continue
  fi

  # only process file-like manifest actions that represent installed/copied files
  case "$action" in
    install-file|install-file-expand-home|copy-file|install-desktop)
      ;;
    backup|backup-exists|skip-backup|run-start|skip)
      # metadata/non-reversible rows for file restoration purposes
      continue
      ;;
    *)
      # unknown action: fail-safe
      warn "Acción no soportada/segura para restauración automática: action=$action path=$path_field (se omite)"
      COUNT_SKIP=$((COUNT_SKIP+1))
      continue
      ;;
  esac

  # validate target path (condition 4)
  safe_dest=""
  if ! safe_dest="$(safe_target_path "$path_field")"; then
    warn "Ruta inválida/fuera de HOME o con escape: $path_field (se omite)"
    COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    continue
  fi

  # condition 1 fail-safe: no reliable installed-version fingerprint in manifest
  # Without a fingerprint we cannot prove the file was NOT modified after install.
  # Policy: do not overwrite/delete automatically; warn.
  if ! can_verify_file_action; then
    warn "No se puede verificar con certeza si el archivo fue modificado después de la instalación (manifest sin huella de versión instalada); se conserva sin cambios: $safe_dest"
    COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    continue
  fi

  # (Unreachable with current policy, kept for future fingerprint support)
  if [[ "$pre" == "yes" ]]; then
    printf '%s|%s|%s\n' "$backup" "$safe_dest" "$comp" >> "$rf"
  elif [[ "$pre" == "no" ]]; then
    printf '%s|%s|%s\n' "$safe_dest" "$orig" "$comp" >> "$rmf"
  else
    printf '%s|%s|%s\n' "$safe_dest" "$orig" "$comp" >> "$sf"
  fi
done

# Process file restores/removals (only reachable if fingerprint policy allows in future)
if [[ $DRY_RUN -eq 1 ]]; then
  log "=== RESUMEN DRY-RUN ==="
  log "Restaurables: $(wc -l < "$rf" 2>/dev/null || echo 0), Eliminables: $(wc -l < "$rmf" 2>/dev/null || echo 0), Omitidos: $(wc -l < "$sf" 2>/dev/null || echo 0)"
  log "Shortcuts revertidos (simulado): $COUNT_SHORTCUT, Shortcuts bloqueados: $COUNT_SHORTCUT_BLOCKED"
  log "Bloqueados por seguridad/verificación: $COUNT_BLOCKED"
  while IFS='|' read -r backup dest comp; do
    [[ -z "$dest" ]] && continue
    log "  [DRY-RUN] Restaurar: $dest <- $backup"
  done < "$rf"
  while IFS='|' read -r dest orig comp; do
    [[ -z "$dest" ]] && continue
    log "  [DRY-RUN] Eliminar (instalador): $dest"
  done < "$rmf"
else
  while IFS='|' read -r backup dest comp; do
    [[ -z "$dest" ]] && continue
    if [[ -z "$backup" ]]; then
      warn "Backup vacío para $dest; se conserva"
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
      continue
    fi
    local_backup=""
    if ! local_backup="$(safe_target_path "$backup")"; then
      # backup may be under BACKUP_BASE (not HOME) - allow if under BACKUP_BASE
      case "$(realpath -m -- "$backup" 2>/dev/null)" in
        "$BACKUP_BASE"/*) local_backup="$(realpath -m -- "$backup")" ;;
        *) warn "Ruta de backup inválida: $backup"; COUNT_BLOCKED=$((COUNT_BLOCKED+1)); continue ;;
      esac
    fi
    if [[ ! -f "$local_backup" ]]; then
      warn "Backup no encontrado: $local_backup - se conserva el archivo actual"
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
      continue
    fi
    # condition 3
    if ! backup_before_modify "$dest" "$comp" "restore-file"; then
      warn "No se pudo crear backup de seguridad; no se restaura: $dest"
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
      continue
    fi
    mkdir -p -- "$(dirname "$dest")"
    cp -a -- "$local_backup" "$dest"
    log "Restaurado: $dest <- $local_backup"
    COUNT_RESTORE=$((COUNT_RESTORE+1))
  done < "$rf"

  while IFS='|' read -r dest orig comp; do
    [[ -z "$dest" ]] && continue
    if [[ -e "$dest" || -L "$dest" ]]; then
      # condition 3
      if ! backup_before_modify "$dest" "$comp" "remove-installed-file"; then
        warn "No se pudo crear backup de seguridad; no se elimina: $dest"
        COUNT_BLOCKED=$((COUNT_BLOCKED+1))
        continue
      fi
      rm -f -- "$dest"
      log "Eliminado (creado por instalador): $dest"
      COUNT_REMOVE=$((COUNT_REMOVE+1))
    fi
  done < "$rmf"

  log "=== RESUMEN RESTORE ==="
  log "Restaurados: $COUNT_RESTORE, Eliminados: $COUNT_REMOVE, Shortcuts revertidos: $COUNT_SHORTCUT"
  log "Bloqueados/omitidos por seguridad: $COUNT_BLOCKED"
  log "Backup de seguridad: $SAFETY_BACKUP_ROOT"
fi

rm -rf -- "$tmpdir"
log "Listo"
