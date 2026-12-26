#!/usr/bin/env bash

set -euo pipefail

choice=$(printf '%s\n' \
  "Bloquear" \
  "Cerrar sesion" \
  "Suspender" \
  "Reiniciar" \
  "Apagar" \
  | rofi -dmenu -i -p "Energia" -no-custom) || exit 0

[ -z "${choice:-}" ] && exit 0

case "$choice" in
  "Bloquear")       gtklock ;;
  "Cerrar sesion")
    if command -v qdbus6 >/dev/null 2>&1; then
      qdbus6 org.kde.Shutdown /Shutdown logout
    elif command -v qdbus-qt6 >/dev/null 2>&1; then
      qdbus-qt6 org.kde.Shutdown /Shutdown logout
    elif command -v qdbus >/dev/null 2>&1; then
      qdbus org.kde.Shutdown /Shutdown logout
    elif command -v loginctl >/dev/null 2>&1; then
      loginctl terminate-session "${XDG_SESSION_ID:-}"
    else
      echo "No se encontró método de cierre de sesión para KDE Plasma." >&2
      exit 1
    fi
    ;;
  "Suspender")      systemctl suspend ;;
  "Reiniciar")      systemctl reboot ;;
  "Apagar")         systemctl poweroff ;;
esac
