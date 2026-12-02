#!/bin/sh
# Verification suite for Transparency Hub (build, bundle, catalog, CLI, coverage, UI).
set -eu
SRC="$(cd "$(dirname "$0")" && pwd)"
VERSION="$(cat "$SRC/VERSION")"
APP="$SRC/dist/Transparency Hub.app"
BIN="${BIN:-$APP/Contents/MacOS/thub}"

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  \033[31m✗\033[0m %s\n' "$1" >&2; }

WORK="$(mktemp -d)"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  echo "› building dist bundle"
  "$SRC/build.sh" dist >/dev/null
fi

echo "› bundle & binary checks"
[ -x "$BIN" ] && ok "binary exists and is executable" || bad "binary missing at $BIN"

ARCHS="$(lipo -info "$BIN" 2>/dev/null || true)"
echo "$ARCHS" | grep -q "arm64" && echo "$ARCHS" | grep -q "x86_64" \
  && ok "universal binary includes arm64 and x86_64" \
  || bad "universal binary check failed: $ARCHS"

plutil -lint "$APP/Contents/Info.plist" >/dev/null 2>&1 \
  && ok "Info.plist passes plutil -lint" \
  || bad "Info.plist invalid"

plutil -lint "$SRC/Resources/Entitlements.plist" >/dev/null 2>&1 \
  && ok "Entitlements.plist passes plutil -lint" \
  || bad "Entitlements.plist invalid"

codesign --verify --deep --strict "$APP" >/dev/null 2>&1 \
  && ok "app bundle passes codesign --verify" \
  || bad "codesign verification failed"

echo "› catalog checks"
python3 - "$SRC" <<'PY' && ok "catalog JSON files valid with expected keys" || bad "catalog JSON check failed"
import json, sys
root = sys.argv[1]
agents = json.load(open(f"{root}/catalog/agents.json"))
assert {"version", "capabilities", "tcc_services", "categories", "tools"}.issubset(agents)
assert len(agents["tools"]) > 0
tables = json.load(open(f"{root}/catalog/tables.json"))
assert {"version", "themes", "levels", "tables"}.issubset(tables)
assert len(tables["tables"]) > 0
PY

echo "› CLI basic checks"
GOT_VER="$("$BIN" --version 2>&1)"
[ "$GOT_VER" = "thub $VERSION" ] && ok "--version prints thub $VERSION" || bad "--version mismatch: $GOT_VER"

"$BIN" --version --json | python3 -c 'import json, sys; d = json.load(sys.stdin); assert d["version"] == sys.argv[1]' "$VERSION" \
  && ok "--version --json valid" || bad "--version --json failed"

"$BIN" --help >/dev/null && ok "--help exits 0" || bad "--help failed"

rc=0; "$BIN" bogus-subcommand >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 1 ] && ok "unknown command exits 1" || bad "unknown command exited $rc (expected 1)"

echo "› demo data checks"
python3 "$SRC/demo/make-demo.py" >/dev/null

for cmd in "agents" "overlap" "summary" "reports" "ondemand" "coverage"; do
  THUB_HOME="$SRC/demo/home" "$BIN" "$cmd" >/dev/null \
    && ok "demo: thub $cmd" || bad "demo: thub $cmd failed"
done

for cmd in "agents --json" "overlap --json" "evidence" "summary --json" "reports --json" "ondemand --json" "coverage --json" "ui-data"; do
  # shellcheck disable=SC2086
  THUB_HOME="$SRC/demo/home" "$BIN" $cmd | python3 -c 'import json, sys; json.load(sys.stdin)' \
    && ok "demo JSON: thub $cmd" || bad "demo JSON failed: thub $cmd"
done

THUB_HOME="$SRC/demo/home" "$BIN" report listening_ports --json \
  | python3 -c 'import json, sys; d = json.load(sys.stdin); assert d["title"] == "listening_ports" and d["rows"] == 3' \
  && ok "demo: thub report listening_ports --json" || bad "demo: thub report listening_ports failed"

echo "› exit codes & coverage regression check"
rc=0; THUB_HOME="$SRC/demo/home" "$BIN" report does_not_exist >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 3 ] && ok "missing report exits 3" || bad "missing report exited $rc (expected 3)"

EMPTY_HOME="$WORK/empty-home"
mkdir -p "$EMPTY_HOME/data"
rc=0; THUB_HOME="$EMPTY_HOME" "$BIN" summary >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] && ok "empty data exits 2" || bad "empty data exited $rc (expected 2)"

# --redact hides the account name, Mac name, and serial number from live output
REDACTED=$(THUB_HOME="$EMPTY_HOME" "$BIN" evidence --json --redact 2>/dev/null || true)
SERIAL=$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformSerialNumber/ {print $4}')
LEAK=""
for v in "$(id -un)" "$(scutil --get ComputerName 2>/dev/null)" "$SERIAL"; do
  [ ${#v} -ge 3 ] && printf '%s' "$REDACTED" | grep -qiF -- "$v" && LEAK="$LEAK $v"
done
if printf '%s' "$REDACTED" | python3 -c 'import json, sys; json.load(sys.stdin)' && [ -z "$LEAK" ]; then
  ok "--redact output is valid JSON with no personal details"
else
  bad "--redact leaked:$LEAK"
fi

COV_HOME="$WORK/cov-home"
mkdir -p "$COV_HOME/data/osquery/test000001"
python3 - "$COV_HOME/data" <<'PY'
import json, os, sys, time
data = sys.argv[1]
osq = os.path.join(data, "osquery", "test000001")
now = int(time.time())
json.dump({"schema_version": 1, "collected_at": now, "as_root": True, "system_extensions": [], "launch_items": [], "running": [], "profiles": [], "mdm": {}, "osquery": [], "apps": []}, open(os.path.join(data, "evidence.json"), "w"))
json.dump({"id": "test000001", "pid": 100, "binary": "/usr/local/bin/osqueryd", "socket": "/var/osquery/osquery.em", "logger_path": "/var/log/osquery", "logger_plugin": "filesystem", "config_plugin": "filesystem", "server": "", "flags": {}}, open(os.path.join(osq, "meta.json"), "w"))
json.dump([{"name": "unlisted_check", "query": "SELECT * FROM fake_unlisted_table;", "interval": "3600", "executions": "1", "last_executed": str(now), "denylisted": "0", "output_size": "0", "wall_time_ms": "1"}], open(os.path.join(osq, "schedule.json"), "w"))
json.dump([], open(os.path.join(osq, "packs.json"), "w"))
open(os.path.join(data, "collected_at"), "w").write(str(now))
PY
THUB_HOME="$COV_HOME" "$BIN" coverage --json | python3 -c '
import json, sys
d = json.load(sys.stdin)
missing = d["tables_not_in_guide"]
assert "fake_unlisted_table" in missing, f"missing fake_unlisted_table: {missing}"
assert "unlisted_check" in missing["fake_unlisted_table"]
' && ok "coverage reports unlisted tables" || bad "coverage failed to report unlisted table"

echo "› native framework checks"
OTOOL_OUT="$(otool -L "$BIN")"
echo "$OTOOL_OUT" | grep -q "SwiftUI.framework" \
  && ok "links native SwiftUI.framework" \
  || bad "missing SwiftUI.framework linkage"
echo "$OTOOL_OUT" | grep -q "Charts.framework" \
  && ok "links native Charts.framework" \
  || bad "missing Charts.framework linkage"
if echo "$OTOOL_OUT" | grep -q "WebKit.framework"; then
  bad "unexpected WebKit.framework linkage"
else
  ok "does not link WebKit.framework"
fi

echo
printf "Result: %d passed, %d failed\n" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
