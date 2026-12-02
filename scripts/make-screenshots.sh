#!/bin/sh
# Captures native macOS screenshots from the demo Mac into docs/screenshots/.
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
APP="$SRC/dist/Transparency Hub.app"

python3 "$SRC/demo/make-demo.py"
if [ ! -x "$APP/Contents/MacOS/thub" ] || [ "${FORCE_REBUILD:-0}" = "1" ]; then
  "$SRC/build.sh" dist
fi

THUB_HOME="$SRC/demo/home" \
THUB_SCREENSHOT_DIR="$SRC/docs/screenshots" \
  "$APP/Contents/MacOS/thub" app

ls -lh "$SRC/docs/screenshots"/*.png
