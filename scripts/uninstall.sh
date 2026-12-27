#!/usr/bin/env bash
set -euo pipefail

DEST_APP="$HOME/Applications/Holdpad.app"
CONFIG_DIR="$HOME/Library/Application Support/Holdpad"
PURGE=0

for arg in "$@"; do
    case "$arg" in
        --purge) PURGE=1 ;;
        *)
            echo "Usage: $0 [--purge]" >&2
            echo "  --purge   Also delete $CONFIG_DIR" >&2
            exit 1
            ;;
    esac
done

echo "==> Stopping Holdpad if running..."
osascript -e 'tell application "Holdpad" to quit' >/dev/null 2>&1 || true
pkill -x Holdpad >/dev/null 2>&1 || true
sleep 0.4

if [[ -d "$DEST_APP" ]]; then
    echo "==> Removing $DEST_APP..."
    rm -rf "$DEST_APP"
else
    echo "==> $DEST_APP not found (already removed)."
fi

if [[ "$PURGE" -eq 1 ]]; then
    if [[ -d "$CONFIG_DIR" ]]; then
        echo "==> Removing configuration directory $CONFIG_DIR..."
        rm -rf "$CONFIG_DIR"
    fi
else
    if [[ -d "$CONFIG_DIR" ]]; then
        echo "==> Preserved configuration at $CONFIG_DIR (pass --purge to remove it)."
    fi
fi

echo "==> Holdpad uninstalled."
