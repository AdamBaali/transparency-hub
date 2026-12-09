#!/bin/sh
# Builds an MDM-ready .pkg installer for /Applications/Transparency Hub.app, plus the optional
# TransparencyHub-Helper .pkg: a LaunchDaemon that keeps a copy of root-only osquery data that
# standard users can read, so the app shows osquery reports without an administrator password.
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

# --- Optional helper: LaunchDaemon that copies root-only osquery data to a folder local users can read.
HELPER_ID="io.github.adambaali.transparency-hub.helper"
HELPER_LABEL="io.github.adambaali.transparency-hub.collector"
HELPER_PKG_NAME="TransparencyHub-Helper-$VERSION.pkg"
HELPER_PKG_PATH="$DIST_DIR/$HELPER_PKG_NAME"
mkdir -p "$WORK/helper-root/Library/LaunchDaemons" "$WORK/helper-scripts"
HELPER_PLIST="$WORK/helper-root/Library/LaunchDaemons/$HELPER_LABEL.plist"
cat > "$HELPER_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$HELPER_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/Transparency Hub.app/Contents/MacOS/thub</string>
    <string>collect</string>
    <string>--out</string>
    <string>/Library/Application Support/TransparencyHub/data</string>
    <string>--shared</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>240</integer>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
</dict>
</plist>
PLIST
chmod 644 "$HELPER_PLIST"
plutil -lint "$HELPER_PLIST" >/dev/null
# Extended attributes would otherwise ship as ._ files next to the plist (COPYFILE_DISABLE below too).
xattr -cr "$WORK/helper-root"

cat > "$WORK/helper-scripts/preinstall" <<PREINSTALL
#!/bin/sh
launchctl bootout system/$HELPER_LABEL 2>/dev/null || true
exit 0
PREINSTALL
cat > "$WORK/helper-scripts/postinstall" <<POSTINSTALL
#!/bin/sh
set -u
mkdir -p "/Library/Application Support/TransparencyHub/data"
chown root:wheel /Library/LaunchDaemons/$HELPER_LABEL.plist
chmod 644 /Library/LaunchDaemons/$HELPER_LABEL.plist
launchctl bootstrap system /Library/LaunchDaemons/$HELPER_LABEL.plist 2>/dev/null \
  || launchctl kickstart -k system/$HELPER_LABEL 2>/dev/null || true
exit 0
POSTINSTALL
chmod +x "$WORK/helper-scripts/preinstall" "$WORK/helper-scripts/postinstall"

COPYFILE_DISABLE=1 pkgbuild \
  --root "$WORK/helper-root" \
  --scripts "$WORK/helper-scripts" \
  --identifier "$HELPER_ID" \
  --version "$VERSION" \
  --install-location / \
  "$WORK/transparency-hub-helper-component.pkg"

cat > "$WORK/helper-distribution.xml" <<DIST
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Transparency Hub Helper v$VERSION</title>
  <options customize="never" require-scripts="false"/>
  <choices-outline>
    <line choice="default"/>
  </choices-outline>
  <choice id="default" title="Transparency Hub Helper">
    <pkg-ref id="$HELPER_ID"/>
  </choice>
  <pkg-ref id="$HELPER_ID" version="$VERSION" onConclusion="none">transparency-hub-helper-component.pkg</pkg-ref>
</installer-gui-script>
DIST

rm -f "$HELPER_PKG_PATH"
productbuild --distribution "$WORK/helper-distribution.xml" --package-path "$WORK" "$HELPER_PKG_PATH"
if [ -n "${SIGN_INSTALLER_IDENTITY:-}" ]; then
  productsign --timestamp --sign "$SIGN_INSTALLER_IDENTITY" "$HELPER_PKG_PATH" "$WORK/signed-helper.pkg"
  mv "$WORK/signed-helper.pkg" "$HELPER_PKG_PATH"
  pkgutil --check-signature "$HELPER_PKG_PATH"
fi
echo "Packaged $HELPER_PKG_PATH"
echo "SHA-256: $(shasum -a 256 "$HELPER_PKG_PATH" | awk '{print $1}')"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "PKG_PATH=$PKG_PATH" >> "$GITHUB_OUTPUT"
  echo "PKG_NAME=$PKG_NAME" >> "$GITHUB_OUTPUT"
  echo "VERSION=$VERSION" >> "$GITHUB_OUTPUT"
fi
