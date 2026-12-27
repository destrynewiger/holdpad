#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_APP="$ROOT_DIR/dist/Holdpad.app"
INSTALL_DIR="$HOME/Applications"
DEST_APP="$INSTALL_DIR/Holdpad.app"

SKIP_BUILD=0
NO_LAUNCH=0
for arg in "$@"; do
    case "$arg" in
        --skip-build) SKIP_BUILD=1 ;;
        --no-launch)  NO_LAUNCH=1 ;;
        *)
            echo "Usage: $0 [--skip-build] [--no-launch]" >&2
            exit 1
            ;;
    esac
done

if [[ "$SKIP_BUILD" -eq 0 || ! -d "$DIST_APP" ]]; then
    "$ROOT_DIR/scripts/build-app.sh"
fi

echo "==> Stopping any running Holdpad instance..."
osascript -e 'tell application "Holdpad" to quit' >/dev/null 2>&1 || true
pkill -x Holdpad >/dev/null 2>&1 || true
sleep 0.4

echo "==> Installing into $DEST_APP..."
mkdir -p "$INSTALL_DIR"
rm -rf "$DEST_APP"
cp -R "$DIST_APP" "$DEST_APP"

if [[ "$NO_LAUNCH" -eq 0 ]]; then
    echo "==> Launching Holdpad..."
    open "$DEST_APP"
fi

cat <<EOF

Holdpad installed at: $DEST_APP

Next steps:
  1. Grant Accessibility permission in:
     System Settings -> Privacy & Security -> Accessibility -> enable Holdpad
     (If you rebuilt and re-signed Holdpad ad-hoc, toggle Holdpad off/on or re-add it.)
  2. Hold Right Command (default) and slide one finger on your trackpad.
  3. Open Holdpad Settings from the menu bar icon to customize keys, zones, buttons, and shapes.
EOF
