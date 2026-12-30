# kde-plasma-dotfiles

Configuración personal de escritorio **KDE Plasma 6** (portable para Arch Linux, Debian, Ubuntu y Fedora) más componentes de entorno: **Kitty**, **Zsh + Powerlevel10k**, **Bash**, **GTK/Xresources**, scripts, y gestión local de wallpapers/temas/iconos.

> **Estado de compatibilidad:** estimada por revisión estática. **No se afirma compatibilidad probada** en otras distribuciones sin pruebas reales en máquina/VM.

## Capturas de pantalla

<!-- Añade capturas reales aquí (no se incluyen imágenes falsas). -->
_Pendiente: agregar capturas reales del escritorio._

## Características

- **KDE Plasma 6 / KWin**: configuración de KWin (`kwinrc`, `kwinrulesrc`), 5 escritorios virtuales, efectos (blur, wobbly, translucency, etc.), decoración `org.kde.darkly`.
- **Paneles y widgets**: definidos en `plasma-org.kde.plasma.desktop-appletsrc` (appmenu, lanzador, icontasks, pager, systemtray, red, volumen, batería, brillo, notificaciones, etc.). Incluye referencias a plugins/wallpapers (algunos externos).
- **Atajos globales**: `kglobalshortcutsrc` / `khotkeysrc` (ver sección de atajos). **Nota:** hay una definición duplicada de `Ctrl+Meta` en ambos archivos (ver sección de límite conocido).
- **Konsole**: perfil + esquema MaterialYou.
- **Kitty** (opcional): config por sesión (`session-config.sh` selecciona `kde.conf` en KDE/Plasma, `rice.conf` en otros). Atajo `Ctrl+Return/Enter`.
- **Zsh**: `.zshrc` + `.p10k.zsh` (Powerlevel10k), fzf, plugins con rutas candidatas.
- **Bash**: `.bashrc`.
- **GTK/Xresources**: ajustes GTK2/GTK3 legacy y cursor.
- **Scripts**: selector/picker de wallpapers (Waywallen), colores Material You, menú de energía.
- **GTKLock** (opcional): config + unit systemd de usuario.

## Estructura del repositorio

```text
kde-plasma-dotfiles/
├── README.md
├── LICENSE
├── THIRD_PARTY_NOTICES.md
├── .gitignore
├── install.sh
├── uninstall.sh
├── restore.sh
├── desktop/        # Plantilla .desktop (selector)
├── plasma/         # Config KDE/Plasma/KWin/Konsole shortcuts
├── hardware/       # Opcional (touchpad/input) - NO por defecto
├── locale/         # Opcional (zona horaria/locale) - NO por defecto (excluido del repo público)
├── konsole/        # Perfil y esquemas de color
├── gtklock/        # Opcional
├── systemd/        # Unidad gtklock.service (no habilitada automáticamente)
├── scripts/        # Scripts de usuario
├── shell/          # .bashrc .zshrc .p10k.zsh .Xresources
├── kitty/          # Config Kitty (opcional)
├── gtk-legacy/     # GTK2 / gtkrc
├── gtk-3.0/        # settings.ini / bookmarks
├── tests/          # Pruebas de manifest/escape
├── docs/           # (vacío, reservado)
├── themes/         # LOCAL, excluido del repo público
├── icons/          # LOCAL, excluido del repo público
└── wallpapers/     # LOCAL, excluido del repo público
    ├── fondos/
    └── themes/
```

## Compatibilidad (estimada, no probada)

| Distro | Estado | Nota |
|---|---|---|
| Arch Linux + KDE Plasma 6 | Origen (autor) | No probado en VM limpia en esta auditoría. |
| Debian + KDE Plasma 6 | No probado | Revisión estática. Paquetes/rutas pueden variar. |
| Ubuntu + KDE Plasma 6 | No probado | Revisión estática. |
| Fedora + KDE Plasma 6 | No probado | Revisión estática. |

Requisitos generales: **KDE Plasma 6** (Wayland o X11). Wayland es el entorno de origen.

## Dependencias

### Obligatorias (según componente)

| Componente | Dependencias |
|---|---|
| Plasma | `plasma-desktop`/Plasma 6, herramientas KDE |
| Kitty | `kitty` |
| Zsh | `zsh` |
| Scripts | `python3`, `sqlite3`, `rofi` (según script) |
| Menú energía | `qdbus6`/`qdbus-qt6`/`qdbus` + `systemctl`/`loginctl` |

### Opcionales

| Dependencia | Motivo |
|---|---|
| `powerlevel10k` | Tema zsh (fallback a prompt básico) |
| `fzf` | Búsqueda en shell |
| `lsd`, `bat`/`batcat` | Aliases/preview (fallback a `ls`/`cat`) |
| `zsh-syntax-highlighting`, `zsh-autosuggestions`, `zsh-sudo` | Plugins zsh (opcionales) |
| `ImageMagick` (`magick`/`convert`) | `wallpaper_colors.sh` |
| `kde-material-you-colors` | Colores Material You (AUR/pip normalmente) |
| `gtklock` | Bloqueo de pantalla |

### Externas

| Dependencia | Nota |
|---|---|
| Waywallen (Flatpak) | **Necesaria para el componente de fondos.** No se incluye su BD/config privada en el repo. Usa `flatpak install flathub org.waywallen.waywallen`. |
| Widgets/temas Plasma de terceros | AndromedaLauncher, org.waywallen.kde, wallpaperEngineKde, Darkly, etc. pueden requerir instalación manual. |
| Fuentes/cursor/temas GTK | FantasqueSansM NF, JetBrainsMono NF, Bibata-Modern-Ice, Papirus, Adwaita, Cantarell (instalar según distro). |

### Nombres de paquetes (referencia, puede variar)

| Paquete | Arch | Debian/Ubuntu | Fedora |
|---|---|---|---|
| qdbus Qt6 | `qt6-tools` (`qdbus6`) | `qt6-tools-dev-tools` (`qdbus-qt6`/`qdbus6`) | `qt6-qttools` |
| bat | `bat` | `bat` (binario `batcat`) | `bat` |
| sqlite | `sqlite` | `sqlite3` | `sqlite` |
| PyGObject/cairo/gtk-layer-shell | `python-gobject python-cairo gtk-layer-shell` | `python3-gi python3-cairo gir1.2-gtk-layer-shell-0.1` | `python3-gobject python3-cairo gtk-layer-shell` |

## Instalación

> No ejecutes el instalador sin revisarlo. Crea/usa backups (el instalador los crea automáticamente).

```bash
git clone https://github.com/Lucifer5421/kde-plasma-dotfiles.git
cd kde-plasma-dotfiles
./install.sh --list
./install.sh --interactive      # recomendado: elegir componentes
./install.sh                    # default seguro (sin hardware/locale)
./install.sh --plasma --scripts # ejemplo
./install.sh --full             # incluye hardware/locale (NO recomendado en otra máquina)
```

### Flags de `install.sh`

- `--list`: Listar componentes y salir.
- `--list-deps`: Mostrar dependencias (obligatorias/opcionales) con candidatos de paquetes por distro (sin instalar).
- `--check-deps`: Comprobar dependencias con verificación real donde aplica (imports Python, comandos). No instala.
- `--plan-deps`: Mostrar plan de instalación de dependencias (NO instala, no usa sudo). Pide confirmación informativa.
- `--install-deps`: Alias temporal de `--plan-deps` (NO instala).
- `--install-picker`: Instala `~/.local/bin/wallpaper_picker.sh`, `~/.local/bin/wallpaper_picker.py` y `~/.local/share/applications/net.local.wallpaper_picker.sh.desktop` (generado desde plantilla, Exec absoluto al usuario). No cambia Ctrl+Meta.
- `--interactive`, `-i`: Menú sí/no por componente.
- `--all`: Todo excepto hardware/locale.
- `--full`: Incluye hardware y locale (NO recomendado).
- `--plasma --picker --kitty --zsh --bash --gtk --themes --icons --wallpapers --scripts --gtklock --hardware --locale --waywallen`
- `--help`, `-h`

### Comportamiento del instalador

- Detecta distro y entorno KDE/Wayland/X11.
- **Modos de dependencias**:
  - `--list-deps`: lista dependencias **obligatorias** y **opcionales** (nombres de paquetes como candidatos por distro, a verificar).
  - `--check-deps`: verificación real donde aplica (`command -v`, import Python de `gi/Gtk/GtkLayerShell/cairo`, presencia de DB Waywallen). No instala.
  - `--plan-deps`: muestra plan por grupos (NO instala, NO sudo). `--install-deps` existe como alias temporal y tampoco instala.
- **Atajo Ctrl+Meta**: se mantiene asociado a `select_wallpaper.sh` (flujo original Waywallen). El instalador no depende de `DO_PICKER` para configurar este atajo.
- **`.desktop` portable**: el repo guarda plantilla sin rutas personales. Al instalar, se genera el `.desktop` destino con `Exec=` absoluto al `HOME` del usuario actual (porque KDE puede no heredar el PATH de la terminal). No se versionan rutas personales.
- **kglobalshortcutsrc**: si falta `python3` y el archivo destino ya existe, el instalador **no aplica merge automático** para evitar sobrescritura insegura; conserva el archivo existente y avisa para revisión manual. Si `python3` está disponible, aplica merge mínimo (solo keys gestionadas) con backup previo.
- **khotkeysrc**: se deja intacto por decisión funcional. Si no existe en destino, puede instalarse la copia del repo; si existe, no se modifica.
- **select_wallpaper.sh**: se conserva como componente del flujo original (Waywallen + watcher).
- No aplica `hardware/` ni `locale/` por defecto.
- Si faltan `themes/icons/wallpapers` (repo principal los excluye), avisa y continúa.
- Crea manifest en el directorio de backup (registro de acciones/valores originales/nuevos). `restore.sh`/`uninstall.sh` usan ese manifest en modo seguro (dry-run por defecto, validación de rutas, backup de seguridad antes de modificar y política fail-safe cuando no hay huella fiable de versión instalada).

## Atajos de teclado

| Atajo | Acción | Origen | Descripción |
|---|---|---|---|
| `Ctrl+Return` (Ctrl+Enter) | Abrir Kitty | `kglobalshortcutsrc` (servicio kitty.desktop) | Lanza la terminal Kitty (atajo directo). |
| `Ctrl+Meta` | Selector de fondos (Waywallen) | `kglobalshortcutsrc` / `khotkeysrc` | Lanza `select_wallpaper.sh` (flujo original). `select_wallpaper.sh` gestiona Waywallen y el watcher de `wallpaper_colors.sh`. |
| `Alt+R` | Navegador Brave | `kglobalshortcutsrc` | Atajo directo. |
| `Ctrl+Shift+X` | Música Glassy | `kglobalshortcutsrc` | Atajo directo. |
| `Meta+E` | Nueva ventana de Nautilus | `kglobalshortcutsrc` | Atajo directo. |

### Nota importante (flujo real)
- **Ctrl+Meta** está asociado a `select_wallpaper.sh` (flujo original Waywallen). Waywallen es necesario para este flujo.
- **Ctrl+Enter** abre Kitty.
- `select_wallpaper.sh` se conserva como componente independiente (Waywallen + watcher + `wallpaper_colors.sh`).
- `wallpaper_picker.sh` / `wallpaper_picker.py` se conservan como componentes opcionales (selector Python con toggle PIDFILE+SIGTERM) y no reemplazan el flujo principal de Ctrl+Meta.

## Scripts

| Script | Función | Dependencias |
|---|---|---|
| `select_wallpaper.sh` | Lanza Waywallen y monitoriza cambios de wallpaper | flatpak + Waywallen. **Flujo**: asegura flatpak/Waywallen → mata y relanza Waywallen → monitoriza `last_wallpaper` en su config → llama `wallpaper_colors.sh` al cambiar → lanza `flatpak run org.waywallen.waywallen`. **No tiene mecanismo de toggle propio**; su función es iniciar el flujo de Waywallen y vigilar cambios. |
| `wallpaper_picker.sh` | Alternar selector de fondos en panal | python3, PyGObject, GtkLayerShell. **Tiene mecanismo de toggle**: si el PID existe → mata el proceso y sale; si no existe → lanza el picker de Python. |
| `wallpaper_picker.py` | Picker GTK (BD Waywallen) | python3, PyGObject, sqlite3, qdbus6/qdbus-qt6/qdbus. Interfaz gráfica hexagonal que lee la BD de Waywallen y permite seleccionar wallpapers. |
| `wallpaper_picker_rofi.sh` | Picker Rofi (fallback) | rofi, sqlite3, ffmpeg, qdbus. Muestra miniaturas desde la BD de Waywallen y aplica la selección vía `busctl`. |
| `wallpaper_colors.sh` | Aplica Material You al wallpaper actual | sqlite3, ImageMagick (`magick`/`convert`), kde-material-you-colors. Lee la config/BD de Waywallen si está disponible; si no, usa la imagen directa. |
| `power-menu.sh` | Menú energía (KDE) | rofi, systemctl, qdbus6/qdbus-qt6/qdbus. |

Los scripts helper **no instalan paquetes automáticamente**; muestran instrucciones si falta una dependencia.

## Wallpapers, themes e icons

- **En disco local (no en git principal):** `wallpapers/` (435 imágenes: 344 fondos + 91 temas), `themes/`, `icons/`.
- **Destino al instalar:** `~/wallpapers/`, `~/.themes/`, `~/.icons/`.
- **Si clonas solo el repo público:** estos directorios no estarán incluidos; `install.sh` avisará y continuará. Cópialos manualmente desde tu respaldo/fuente.
- **Waywallen:** usa su propia BD/config Flatpak (externa). Las imágenes locales y la BD de Waywallen son cosas distintas. Waywallen es una **dependencia necesaria** para el flujo original `Ctrl+Meta → select_wallpaper.sh → Waywallen`. El instalador detecta si falta y muestra cómo instalarla mediante Flatpak.
- **Licencias:** no verificadas para muchos recursos de terceros. Ver `THIRD_PARTY_NOTICES.md`.

## Prepublicación / exclusiones del repo público

- `themes/`, `icons/` y `wallpapers/` permanecen localmente pero están excluidos por `.gitignore` (tamaño/licencias no confirmadas). No deben publicarse.
- **Política de tamaño:** ningún archivo >100 MB debe entrar en una futura publicación; revisar también archivos >50 MB antes de publicar.
- Se excluyen por `.gitignore` configuraciones locales/máquina-específicas o de preferencia personal:
  - `hardware/kwinoutputconfig.json` (salidas/monitor específicas de máquina).
  - `plasma/plasma-localerc` (locale personal).
  - `plasma/user-dirs.dirs` (rutas XDG personales).
  - `plasma/mimeapps.list` (asociaciones de aplicaciones personales).
  - `locale/ktimezonedrc` (timezone/preferencia regional personal).
- Se mantiene `hardware/kcminputrc` y el directorio `hardware/` (componente opcional, no usado por defecto).
- `locale/ktimezonedrc` se mantiene localmente pero está excluido del repo público: no está en el índice ni en el commit actual (desrastreado), aunque permanece físicamente en el repositorio local.
- `docs/` permanece vacío (reservado), sin `.gitkeep`.
- La metadata Git del commit actual utiliza una dirección GitHub noreply; el correo personal anterior no aparece en el historial de la rama.

## Backups, restauración y desinstalación

- Backups del instalador: `~/.kde-plasma-dotfiles-backup/<timestamp>/` (contiene `manifest.tsv`).
- Backups de seguridad (antes de modificar en restore/uninstall): `~/.kde-plasma-dotfiles-backup/restore-safety-<timestamp>/` y `~/.kde-plasma-dotfiles-backup/uninstall-safety-<timestamp>/`.

```bash
# Restore (por defecto: DRY-RUN seguro, sin cambios)
./restore.sh --list
./restore.sh --dry-run                        # preview del backup más reciente
./restore.sh --dry-run --plasma               # preview filtrado por componente
./restore.sh --restore                        # restauración real del backup más reciente
./restore.sh --restore --backup <backup_dir>  # restauración real de un backup específico
./restore.sh --restore <backup_dir>           # forma posicional compatible

# Uninstall (por defecto: DRY-RUN seguro, sin cambios)
./uninstall.sh --list
./uninstall.sh --dry-run
./uninstall.sh --dry-run --plasma
./uninstall.sh --apply                        # desinstalación real (solo entradas elegibles)
./uninstall.sh --apply --plasma
```

### Comportamiento seguro (restore/uninstall)

- **Solo lectura por defecto:** sin `--restore` (restore) o sin `--apply` (uninstall), se ejecuta en modo dry-run.
- **Manifest como fuente:** solo se consideran entradas del `manifest.tsv` seleccionado.
- **Filtrado por componente:** `--plasma`, `--picker`, `--kitty`, etc. (coincidencia exacta del campo `component`).
- **Rutas seguras:** se rechazan rutas fuera de `$HOME`, con `..` o escapes por symlink. Las rutas sintéticas de `set-shortcut` se procesan solo por su manejador específico.
- **Backup de seguridad antes de modificar:** si no se puede crear, no se ejecuta la modificación.
- **Atajos (`set-shortcut`):** solo se revierten si el valor actual coincide exactamente con `new` registrado en el manifest; si fue modificado después, se conserva y se avisa.
- **Política fail-safe para manifests sin huella fiable:** los manifests actuales (9 columnas) no guardan hash de la versión instalada. Por eso, para archivos normales (`install-file`, `install-file-expand-home`, `copy-file`, `install-desktop`) restore/uninstall **no sobrescriben ni eliminan automáticamente** cuando no pueden verificar con certeza que el archivo no fue modificado después de la instalación; conservan el archivo y muestran advertencia.
- **No borrado masivo:** no se borran en masa `~/.themes`, `~/.icons`, `~/wallpapers`.

## Limitaciones conocidas

- Compatibilidad Arch/Debian/Ubuntu/Fedora **estimada, no probada**.
- Hardware/locale son específicos de la máquina de origen (no usar por defecto).
- Algunos widgets/temas/fuentes son externos y pueden faltar.
- **Límite conocido:** `Ctrl+Meta` aparece definido en `khotkeysrc` y también en `kglobalshortcutsrc`. Esto puede generar duplicación/conflicto de atajo. Se documenta; no se unifica automáticamente.
- Paquetes de iconos/cursor/tema (`Papirus`, `Bibata-Modern-Ice`, `Adwaita`/fuentes) son candidatos: verificar en tu distro.
- `kde-material-you-colors` puede no estar en repos oficiales (AUR/pip como candidato).
- **Manifests antiguos sin huella instalada:** por política fail-safe, los archivos normales no se eliminan/restauran automáticamente si no se puede verificar su estado con certeza (se conserva y se avisa). Las filas `set-shortcut` sí pueden revertirse cuando el valor actual coincide con `new`.
- **Propuesta futura (no implementada):** registrar huella de versión instalada (`installed_sha256`/tamaño) en futuras instalaciones para permitir verificación segura de modificaciones posteriores.

## Licencia

- Config/scripts propios: `LICENSE` (MIT). Ajusta el titular si corresponde.
- Recursos de terceros: `THIRD_PARTY_NOTICES.md`. **No redistribuir públicamente** recursos con licencia no verificada.
