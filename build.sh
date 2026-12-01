#!/bin/sh
# Builds "Transparency Hub.app" (app and CLI in one binary) into ~/Applications
# and links the CLI as ~/.local/bin/thub when that folder exists.
set -eu
SRC="$(cd "$(dirname "$0")" && pwd)"
APP="${1:-$HOME/Applications/Transparency Hub.app}"
GEN="$(mktemp -d)"
trap 'rm -rf "$GEN"' EXIT

# Embed the catalogs so the binary works with no other files next to it.
embed() { printf 'let %s = ##"""\n' "$1"; if [ -f "$2" ]; then cat "$2"; else printf '{}'; fi; printf '\n"""##\n'; }
{
  embed builtinKnowledgeJSON "$SRC/catalog/tables.json"
  embed builtinAgentsJSON "$SRC/catalog/agents.json"
  # Optional: published definitions for the Fleet plugin, made by tools/fleet_import_gitops.py.
  embed builtinPublishedJSON "$SRC/catalog/published.json"
} > "$GEN/Catalogs.swift"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -o "$APP/Contents/MacOS/thub" "$SRC"/Sources/*.swift "$GEN/Catalogs.swift" -framework Cocoa -framework WebKit
cp "$SRC/Resources/index.html" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Transparency Hub</string>
  <key>CFBundleIdentifier</key><string>io.github.transparency-hub</string>
  <key>CFBundleExecutable</key><string>thub</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [ -d "$HOME/.local/bin" ]; then
  ln -sf "$APP/Contents/MacOS/thub" "$HOME/.local/bin/thub"
  echo "Linked CLI: $HOME/.local/bin/thub"
fi
