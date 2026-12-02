#!/bin/sh
# Builds an MDM-ready .pkg installer for /Applications/Transparency Hub.app.
#
#   scripts/build-pkg.sh
#   SIGN_INSTALLER_IDENTITY="Developer ID Installer: Name (TEAMID)" scripts/build-pkg.sh
#
# Uses dist/Transparency Hub.app (building via ./build.sh dist if absent or FORCE_REBUILD=1).
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$SRC/VERSION")"
DIST_DIR="$SRC/dist"
APP_DIR="$DIST_DIR/Transparency Hub.app"
PKG_NAME="TransparencyHub-$VERSION.pkg"
PKG_PATH="$DIST_DIR/$PKG_NAME"

if [ ! -d "$APP_DIR" ] || [ "${FORCE_REBUILD:-0}" = "1" ]; then
  "$SRC/build.sh" dist
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/root" "$WORK/scripts" "$DIST_DIR"
# Preserve extended attributes and code signatures from the built app bundle.
ditto "$APP_DIR" "$WORK/root/Transparency Hub.app"

cat > "$WORK/scripts/preinstall" <<'PREINSTALL'
#!/bin/sh
set -u
BUNDLE_ID="io.github.adambaali.transparency-hub"
RUNNING_FLAG="/tmp/.transparency_hub_was_running"
rm -f "$RUNNING_FLAG"

console_user="$(stat -f "%Su" /dev/console 2>/dev/null || echo "root")"
if [ "$console_user" = "root" ] || [ "$console_user" = "loginwindow" ]; then
  exit 0
fi

if osascript -e "application id \"$BUNDLE_ID\" is running" 2>/dev/null | grep -qi "true"; then
  touch "$RUNNING_FLAG"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" 2>/dev/null || true
  i=0
  while [ "$i" -lt 10 ]; do
    if ! pgrep -f "Transparency Hub.app/Contents/MacOS/thub" >/dev/null 2>&1; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done
  if pgrep -f "Transparency Hub.app/Contents/MacOS/thub" >/dev/null 2>&1; then
    pkill -f "Transparency Hub.app/Contents/MacOS/thub" 2>/dev/null || true
    sleep 1
  fi
fi
exit 0
PREINSTALL
chmod +x "$WORK/scripts/preinstall"

cat > "$WORK/scripts/postinstall" <<'POSTINSTALL'
#!/bin/sh
set -u
APP_PATH="/Applications/Transparency Hub.app"
RUNNING_FLAG="/tmp/.transparency_hub_was_running"

chown -R root:admin "$APP_PATH"
chmod -R 755 "$APP_PATH"
chmod +x "$APP_PATH/Contents/MacOS/thub"

mkdir -p /usr/local/bin
ln -sf "$APP_PATH/Contents/MacOS/thub" /usr/local/bin/thub

if [ -f "$RUNNING_FLAG" ]; then
  rm -f "$RUNNING_FLAG"
  console_user="$(stat -f "%Su" /dev/console 2>/dev/null || echo "root")"
  if [ "$console_user" != "root" ] && [ "$console_user" != "loginwindow" ]; then
    sudo -u "$console_user" open "$APP_PATH" 2>/dev/null || true
  fi
fi
exit 0
POSTINSTALL
chmod +x "$WORK/scripts/postinstall"

COMPONENT_PKG="$WORK/transparency-hub-component.pkg"
pkgbuild \
  --root "$WORK/root" \
  --scripts "$WORK/scripts" \
  --identifier io.github.adambaali.transparency-hub \
  --version "$VERSION" \
  --install-location /Applications \
  "$COMPONENT_PKG"

DIST_XML="$WORK/distribution.xml"
cat > "$DIST_XML" <<DIST
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Transparency Hub v$VERSION</title>
  <options customize="never" require-scripts="false"/>
  <choices-outline>
    <line choice="default"/>
  </choices-outline>
  <choice id="default" title="Transparency Hub">
    <pkg-ref id="io.github.adambaali.transparency-hub"/>
  </choice>
  <pkg-ref id="io.github.adambaali.transparency-hub" version="$VERSION" onConclusion="none">transparency-hub-component.pkg</pkg-ref>
</installer-gui-script>
DIST

rm -f "$PKG_PATH"
productbuild \
  --distribution "$DIST_XML" \
  --package-path "$WORK" \
  "$PKG_PATH"

if [ -n "${SIGN_INSTALLER_IDENTITY:-}" ]; then
  SIGNED_PKG="$WORK/signed.pkg"
  productsign --timestamp --sign "$SIGN_INSTALLER_IDENTITY" "$PKG_PATH" "$SIGNED_PKG"
  mv "$SIGNED_PKG" "$PKG_PATH"
  pkgutil --check-signature "$PKG_PATH"
fi

echo "Packaged $PKG_PATH"
echo "SHA-256: $(shasum -a 256 "$PKG_PATH" | awk '{print $1}')"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "PKG_PATH=$PKG_PATH" >> "$GITHUB_OUTPUT"
  echo "PKG_NAME=$PKG_NAME" >> "$GITHUB_OUTPUT"
  echo "VERSION=$VERSION" >> "$GITHUB_OUTPUT"
fi
