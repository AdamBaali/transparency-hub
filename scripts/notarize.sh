#!/bin/sh
# Notarises and staples a Developer ID signed build made with `./build.sh dist`
# or `scripts/build-pkg.sh`. Pass a target (.zip or .pkg) or omit to process
# dist/TransparencyHub-$VERSION.zip (and .pkg if present).
#
# One-time setup, which stores the credentials in your keychain:
#   xcrun notarytool store-credentials transparency-hub \
#     --apple-id you@example.com --team-id TEAMID --password <app-specific password>
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$SRC/VERSION")"
APP="$SRC/dist/Transparency Hub.app"
ZIP="$SRC/dist/TransparencyHub-$VERSION.zip"
PKG="$SRC/dist/TransparencyHub-$VERSION.pkg"
PROFILE="${NOTARY_PROFILE:-transparency-hub}"

submit_and_wait() {
  artifact="$1"
  echo "Submitting $artifact for notarisation..."
  out_file="$(mktemp)"
  rc=0
  xcrun notarytool submit "$artifact" --keychain-profile "$PROFILE" --wait --timeout 30m >"$out_file" 2>&1 || rc=$?
  cat "$out_file"
  sub_id="$(awk '/^[[:space:]]*id:/ { print $2; exit }' "$out_file" | tr -d ',')"
  status="$(awk '/^[[:space:]]*status:/ { print $2 }' "$out_file" | tail -n 1)"
  rm -f "$out_file"

  if [ "$rc" -ne 0 ] || [ "$status" = "Invalid" ] || [ "$status" = "Rejected" ]; then
    echo "Notarisation failed for $artifact" >&2
    if [ -n "$sub_id" ]; then
      echo "Fetching notarytool log for $sub_id..." >&2
      xcrun notarytool log "$sub_id" --keychain-profile "$PROFILE" >&2 || true
    fi
    exit 1
  fi
}

notarize_target() {
  target="$1"
  case "$target" in
    *.zip)
      submit_and_wait "$target"
      xcrun stapler staple "$APP"
      xcrun stapler validate "$APP"
      # Re-zip so the download carries the stapled ticket and works offline.
      rm -f "$target" && ditto -c -k --keepParent "$APP" "$target"
      spctl --assess --type execute --verbose "$APP"
      echo "Notarised: $target"
      ;;
    *.pkg)
      submit_and_wait "$target"
      xcrun stapler staple "$target"
      xcrun stapler validate "$target"
      spctl --assess --type install --verbose "$target"
      echo "Notarised: $target"
      ;;
    *)
      echo "Unsupported artefact for notarisation: $target" >&2
      exit 1
      ;;
  esac
}

if [ "$#" -ge 1 ]; then
  for t in "$@"; do
    notarize_target "$t"
  done
else
  notarize_target "$ZIP"
  if [ -f "$PKG" ] && pkgutil --check-signature "$PKG" >/dev/null 2>&1; then
    notarize_target "$PKG"
  fi
fi
