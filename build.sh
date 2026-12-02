#!/bin/sh
# Builds "Transparency Hub.app": one universal binary (Apple silicon and Intel) that is both
# the app and the `thub` CLI.
#
#   ./build.sh                      ad hoc signed, installed to ~/Applications, CLI linked
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./build.sh dist
#                                   Developer ID signed with the hardened runtime, zipped in dist/
#
# Notarise a signed build with scripts/notarize.sh.
set -eu
SRC="$(cd "$(dirname "$0")" && pwd)"
VERSION="$(cat "$SRC/VERSION")"
BUILD="$(git -C "$SRC" rev-list --count HEAD 2>/dev/null || echo 1)"
MODE="${1:-install}"
if [ "$MODE" = "dist" ]; then
  OUT="$SRC/dist"; APP="$OUT/Transparency Hub.app"
else
  OUT="$HOME/Applications"; APP="$OUT/Transparency Hub.app"
fi
GEN="$(mktemp -d)"
trap 'rm -rf "$GEN"' EXIT

# Embed the catalogs so the binary works with no other files next to it.
embed() { printf 'let %s = ##"""\n' "$1"; if [ -f "$2" ]; then cat "$2"; else printf '{}'; fi; printf '\n"""##\n'; }
{
  embed builtinKnowledgeJSON "$SRC/catalog/tables.json"
  embed builtinAgentsJSON "$SRC/catalog/agents.json"
} > "$GEN/Catalogs.swift"

# macOS 13 is the oldest supported release. FoundationModels only exists on macOS 26 and later,
# so link it weakly: older Macs then start normally and simply do not offer the AI button.
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" -o "$GEN/thub-$arch" "$SRC"/Sources/*.swift "$GEN/Catalogs.swift" \
    -framework Cocoa -framework WebKit -Xlinker -weak_framework -Xlinker FoundationModels
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create -output "$APP/Contents/MacOS/thub" "$GEN/thub-arm64" "$GEN/thub-x86_64"
cp "$SRC/Resources/index.html" "$SRC/Resources/AppIcon.icns" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Transparency Hub</string>
  <key>CFBundleDisplayName</key><string>Transparency Hub</string>
  <key>CFBundleIdentifier</key><string>io.github.adambaali.transparency-hub</string>
  <key>CFBundleExecutable</key><string>thub</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>MIT License. Transparency Hub contributors.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

if [ -n "${SIGN_IDENTITY:-}" ]; then
  # Notarisation requires the hardened runtime and a secure timestamp.
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=1 "$APP"
else
  codesign --force --sign - "$APP" >/dev/null
fi
echo "Built $APP ($VERSION, build $BUILD)"

if [ "$MODE" = "dist" ]; then
  ditto -c -k --keepParent "$APP" "$OUT/TransparencyHub-$VERSION.zip"
  echo "Packaged $OUT/TransparencyHub-$VERSION.zip"
elif [ -d "$HOME/.local/bin" ]; then
  ln -sf "$APP/Contents/MacOS/thub" "$HOME/.local/bin/thub"
  echo "Linked CLI: $HOME/.local/bin/thub"
fi
