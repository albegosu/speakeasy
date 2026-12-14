#!/usr/bin/env bash
# Install/remove the login autostart LaunchAgent for english-tutor.
# Usage: ./install-autostart.sh [install|uninstall|status]
set -euo pipefail

cd "$(dirname "$0")"
DIR="$(pwd)"
LABEL="com.albegosu.english-tutor"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
TEMPLATE="$DIR/$LABEL.plist.template"
ACTION="${1:-install}"

case "$ACTION" in
  install)
    if [ ! -x "$DIR/EnglishTutor.app/Contents/MacOS/EnglishTutor" ]; then
        echo "[tutor] La app no está compilada — ejecutando macos/build.sh…"
        bash "$DIR/macos/build.sh"
    fi
    mkdir -p "$HOME/Library/LaunchAgents"
    sed "s|__DIR__|$DIR|g" "$TEMPLATE" > "$PLIST"
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    echo "[tutor] Autostart instalado: $PLIST"
    echo "[tutor] Se activará al próxima inicio de sesión (y ya arranca el servidor ahora)."
    echo "[tutor] Logs: /tmp/english-tutor-launchd.log"
    ;;
  uninstall)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "[tutor] Autostart desinstalado."
    ;;
  status)
    launchctl print "gui/$(id -u)/$LABEL" 2>/dev/null | head -20 || echo "[tutor] No instalado."
    ;;
  *)
    echo "Uso: $0 [install|uninstall|status]"; exit 1
    ;;
esac