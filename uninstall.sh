#!/usr/bin/env bash
set -euo pipefail

BACKUP_BASE="${HOME}/.kde-plasma-dotfiles-backup"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TS="$(date +%Y%m%d-%H%M%S)"
RUN_ID="${TS}-$$-${RANDOM}"
SAFETY_BACKUP_ROOT="${BACKUP_BASE}/uninstall-safety-${RUN_ID}"

log(){ printf '%s\n' "$*"; }
warn(){ printf 'WARN: %s\n' "$*" >&2; }
die(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
Uso: ./uninstall.sh [opciones] [backup_dir]

Desinstala/revierte cambios registrados en manifest.tsv (modo seguro).

Opciones:
  --dry-run           Solo muestra lo que haría (por defecto si no se indica --apply).
  --apply             Ejecuta la desinstalación real (requiere manifest válido).
  --list              Lista acciones/entradas del manifest (solo lectura).
  --backup <dir>      Usa un directorio de backup específico.
  --picker|--plasma|--kitty|--zsh|--bash|--gtk|--scripts|--gtklock|--hardware|--locale|--themes|--icons|--wallpapers
                      Filtra por componente (coincidencia exacta en manifest).
  -h, --help          Muestra esta ayuda.

Comportamiento seguro:
  - Sin --apply, el modo por defecto es --dry-run.
  - Solo actúa sobre entradas del manifest (no borrado masivo).
  - No elimina/sobrescribe archivos si no se puede verificar con certeza que no fueron modificados después de la instalación.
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
APPLY=0
LIST=0
COMPONENT=""
BACKUP_DIR_ARG=""
MODE_EXPLICIT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; MODE_EXPLICIT=1; shift ;;
    --apply) APPLY=1; MODE_EXPLICIT=1; shift ;;
    --list) LIST=1; shift ;;
    --backup) [[ $# -ge 2 ]] || { echo "ERROR: --backup requiere ruta" >&2; exit 2; }; BACKUP_DIR_ARG="$2"; shift 2 ;;
    --picker|--plasma|--kitty|--zsh|--bash|--gtk|--scripts|--gtklock|--hardware|--locale|--themes|--icons|--wallpapers)
      COMPONENT="${1#--}"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Opción desconocida: $1" >&2; usage; exit 2 ;;
    *)
      if [[ -z "$BACKUP_DIR_ARG" ]]; then BACKUP_DIR_ARG="$1"; shift; else echo "Argumento inesperado: $1" >&2; usage; exit 2; fi
      ;;
  esac
done

if [[ $MODE_EXPLICIT -eq 0 ]]; then
  DRY_RUN=1
fi
if [[ $APPLY -eq 1 ]]; then
  DRY_RUN=0
fi

# ------------------------- path safety -------------------------
is_under_home() {
  local p="$1"
  [[ "$p" == "$HOME" || "$p" == "$HOME/"* ]]
}

safe_target_path() {
  local raw="$1"
  [[ -n "$raw" ]] || return 1
  if [[ "$raw" == *".."* ]]; then
    return 1
  fi
  local candidate="$raw"
  if [[ "$candidate" != /* ]]; then
    candidate="$HOME/$candidate"
  fi
  local resolved
  resolved="$(realpath -m -- "$candidate" 2>/dev/null)" || return 1
  is_under_home "$resolved" || return 1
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
  local raw="$1"
  [[ -n "$raw" ]] || return 1
  if [[ "$raw" != *":["* ]]; then
    return 1
  fi
  local file_part="${raw%%:\[*}"
  local rest="${raw#*:}"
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
  [[ -e "$target" || -L "$target" ]] || return 0
  local rel
  if is_under_home "$target"; then
    rel="${target#$HOME/}"
  else
    return 1
  fi
  local dest="$SAFETY_BACKUP_ROOT/$rel"
  mkdir -p -- "$(dirname "$dest")" || return 1
  if [[ ! -e "$dest" && ! -L "$dest" ]]; then
    cp -a -- "$target" "$dest" || return 1
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -Iseconds)" "$operation" "$component" "$target" "$dest" >> "$SAFETY_MANIFEST"
  return 0
}

# ------------------------- hashing / verification -------------------------

manifest_unescape_field() {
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
    printf '%s' "$v" | sed -e 's/\\t/\t/g' -e 's/\\n/\n/g' -e 's/\\r/\r/g' -e 's/\\\\/\\/g'
  fi
}

tsv_get() {
  local line="$1" idx="$2"
  local raw
  raw="$(printf '%s\n' "$line" | cut -f"$idx")"
  manifest_unescape_field "$raw"
}

can_verify_file_action() {
  # No reliable installed-version fingerprint in current 9-column manifest.
  return 1
}

shortcut_current_equals_new() {
  local file="$1" section="$2" key="$3" expected_new="$4"
  if ! have python3; then
    return 2
  fi
  python3 - "$file" "$section" "$key" "$expected_new" <<'PY'
import sys, re, os
path, section, key, expected = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
if not os.path.exists(path):
    sys.exit(1)
text = open(path, encoding='utf-8', errors='replace').read()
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
sys.exit(0 if cur == expected else 1)
PY
}

revert_shortcut_row() {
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

  if ! backup_before_modify "$realfile" "$component" "revert-shortcut"; then
    warn "set-shortcut: no se pudo crear backup de seguridad; no se modifica: $realfile"
    return 1
  fi

  python3 - "$realfile" "$section" "$key" "$preexisted" "$original" <<'PY'
import sys, re, os, tempfile
path, section, key, preexisted, original = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
text = open(path, encoding='utf-8', errors='replace').read() if os.path.exists(path) else ''
lines = text.splitlines(keepends=True)
blocks = []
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
                changed=True
            continue
        new_blines.append(line)
    if (not key_found) and preexisted == 'yes':
        if new_blines and not new_blines[-1].endswith('\n'):
            new_blines[-1] = new_blines[-1] + '\n'
        new_blines.append(key + '=' + original + '\n')
        changed=True
    blocks[i]=(name,new_blines)
    break

if not found_sec:
    if preexisted == 'yes':
        blocks.append((section, ['['+section+']\n', key + '=' + original + '\n']))
        changed=True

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
    if [[ -f "$arg" ]]; then
      dir="$(dirname -- "$arg")"
    else
      dir="${arg%/}"
    fi
    local resolved
    resolved="$(realpath -m -- "$dir" 2>/dev/null)" || die "Ruta de backup inválida: $arg"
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
BMANIFEST="$(select_manifest "$BACKUP_DIR_ARG" || true)"
if [[ -z "$BMANIFEST" ]]; then
  log "No manifest"
  exit 1
fi

if [[ $LIST -eq 1 ]]; then
  log "Manifest: $BMANIFEST"
  log "Modo: LIST (solo lectura, sin cambios)"
  if [[ -n "$COMPONENT" ]]; then log "Filtro de componente: $COMPONENT"; fi
  mapfile -t LINES < <(tail -n +2 "$BMANIFEST" 2>/dev/null || true)
  total=0; candidates=0; shortcuts=0; blocked=0; skips=0
  declare -A COMPS=()
  for line in "${LINES[@]}"; do
    [[ -z "$line" ]] && continue
    action="$(tsv_get "$line" 2)"
    comp="$(tsv_get "$line" 3)"
    path_field="$(tsv_get "$line" 4)"
    pre="$(tsv_get "$line" 5)"
    if [[ -n "$COMPONENT" && "$comp" != "$COMPONENT" ]]; then continue; fi
    total=$((total+1))
    [[ -n "$comp" ]] && COMPS["$comp"]=1
    case "$action" in
      set-shortcut)
        shortcuts=$((shortcuts+1))
        log "  [would-revert-shortcut] component=$comp preexisted=$pre path=$path_field"
        ;;
      install-file|install-file-expand-home|copy-file|install-desktop)
        if [[ "$pre" == "no" ]]; then
          candidates=$((candidates+1))
          log "  [blocked-unverifiable] component=$comp preexisted=$pre path=$path_field (sin huella fiable de versión instalada; no se eliminará automáticamente)"
          blocked=$((blocked+1))
        else
          skips=$((skips+1))
          log "  [would-skip] component=$comp preexisted=$pre path=$path_field (archivo preexistente; se conserva)"
        fi
        ;;
      backup|backup-exists|skip-backup|run-start|skip)
        skips=$((skips+1))
        ;;
      *)
        skips=$((skips+1))
        log "  [would-skip] component=$comp action=$action path=$path_field"
        ;;
    esac
  done
  log "--- Resumen ---"
  log "Total entradas consideradas: $total"
  log "Candidatos eliminación (bloqueados por política fail-safe sin huella): $candidates"
  log "Shortcuts candidatos a reversión (solo si current==new): $shortcuts"
  log "Omitidos/preexistentes/metadatos: $skips"
  log "Bloqueados/no verificables: $blocked"
  comps_list=""
  for k in "${!COMPS[@]}"; do comps_list+="$k "; done
  comps_list="${comps_list:-ninguno}"
  log "Componentes: ${comps_list% }"
  exit 0
fi

log "Manifest: $BMANIFEST"
if [[ -n "$COMPONENT" ]]; then log "Filtro de componente: $COMPONENT"; fi
if [[ $DRY_RUN -eq 1 ]]; then
  log "Modo: DRY-RUN (no se realizan cambios reales)"
else
  log "Modo: APPLY (real)"
fi

mapfile -t LINES < <(tail -n +2 "$BMANIFEST" 2>/dev/null || true)

COUNT_REMOVED=0
COUNT_SHORTCUT=0
COUNT_SKIPPED=0
COUNT_BLOCKED=0

for line in "${LINES[@]}"; do
  [[ -z "$line" ]] && continue
  action="$(tsv_get "$line" 2)"
  comp="$(tsv_get "$line" 3)"
  path_field="$(tsv_get "$line" 4)"
  pre="$(tsv_get "$line" 5)"
  backup="$(tsv_get "$line" 6)"
  orig="$(tsv_get "$line" 7)"
  newv="$(tsv_get "$line" 8)"

  # component filter (preserve existing behavior)
  if [[ -n "$COMPONENT" ]]; then
    if [[ "$comp" != "$COMPONENT" ]]; then
      continue
    fi
  fi
  if [[ -z "$comp" && -n "$COMPONENT" ]]; then
    warn "Entrada con componente vacío omitida al solicitar componente: $COMPONENT"
    COUNT_SKIPPED=$((COUNT_SKIPPED+1))
    continue
  fi

  if [[ "$action" == "set-shortcut" ]]; then
    if revert_shortcut_row "$([[ $DRY_RUN -eq 1 ]] && echo dry-run || echo restore)" "$comp" "$path_field" "$pre" "$orig" "$newv"; then
      COUNT_SHORTCUT=$((COUNT_SHORTCUT+1))
    else
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    fi
    continue
  fi

  case "$action" in
    install-file|install-file-expand-home|copy-file|install-desktop) ;;
    *) continue ;;
  esac

  safe_dest=""
  if ! safe_dest="$(safe_target_path "$path_field")"; then
    warn "Ruta inválida/fuera de HOME o con escape: $path_field (se omite)"
    COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    continue
  fi

  if [[ "$pre" != "no" ]]; then
    log "  [SKIP] Preexistente/conservado: $safe_dest"
    COUNT_SKIPPED=$((COUNT_SKIPPED+1))
    continue
  fi

  # condition 1 fail-safe: no reliable installed-version fingerprint in manifest
  if ! can_verify_file_action; then
    warn "No se puede verificar con certeza si el archivo fue modificado después de la instalación (manifest sin huella de versión instalada); se conserva sin cambios: $safe_dest"
    COUNT_BLOCKED=$((COUNT_BLOCKED+1))
    continue
  fi

  # unreachable with current policy (kept for future fingerprint support)
  if [[ $DRY_RUN -eq 1 ]]; then
    log "  [DRY-RUN] Eliminar: $safe_dest"
    continue
  fi
  if [[ -e "$safe_dest" || -L "$safe_dest" ]]; then
    if ! backup_before_modify "$safe_dest" "$comp" "uninstall-remove"; then
      warn "No se pudo crear backup de seguridad; no se elimina: $safe_dest"
      COUNT_BLOCKED=$((COUNT_BLOCKED+1))
      continue
    fi
    rm -f -- "$safe_dest"
    log "Eliminado: $safe_dest"
    COUNT_REMOVED=$((COUNT_REMOVED+1))
  else
    log "  [SKIP] No existe: $safe_dest"
    COUNT_SKIPPED=$((COUNT_SKIPPED+1))
  fi
done

log "=== RESUMEN UNINSTALL ==="
log "Eliminados: $COUNT_REMOVED, Shortcuts revertidos: $COUNT_SHORTCUT, Omitidos: $COUNT_SKIPPED, Bloqueados: $COUNT_BLOCKED"
if [[ $DRY_RUN -eq 0 ]]; then
  log "Backup de seguridad: $SAFETY_BACKUP_ROOT"
fi
log "Listo"
