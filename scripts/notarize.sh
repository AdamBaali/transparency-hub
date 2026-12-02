#!/bin/sh
# Notarises and staples a Developer ID signed build made with `./build.sh dist`.
# One-time setup, which stores the credentials in your keychain:
#   xcrun notarytool store-credentials transparency-hub \
#     --apple-id you@example.com --team-id TEAMID --password <app-specific password>
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$SRC/VERSION")"
APP="$SRC/dist/Transparency Hub.app"
ZIP="$SRC/dist/TransparencyHub-$VERSION.zip"
PROFILE="${NOTARY_PROFILE:-transparency-hub}"

xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
# Re-zip so the download carries the stapled ticket and works offline.
rm -f "$ZIP" && ditto -c -k --keepParent "$APP" "$ZIP"
spctl --assess --type execute --verbose "$APP"
echo "Notarised: $ZIP"
