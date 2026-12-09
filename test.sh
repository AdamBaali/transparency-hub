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

echo "› README claims match the catalogue"
python3 - "$SRC" <<'PY' && ok "README tool and table counts match the catalogue" || bad "README counts are out of date"
import json, re, sys
src = sys.argv[1]
readme = open(src + "/README.md").read()
tools = len(json.load(open(src + "/catalog/agents.json"))["tools"])
tables = len(json.load(open(src + "/catalog/tables.json"))["tables"])
sys.exit(0 if re.search(rf"\b{tools} tools\b", readme) and re.search(rf"\({tables} tables\)", readme) else 1)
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

echo "› what changed since last seen (issue #3)"
CH_HOME="$WORK/changes-home"
cp -R "$SRC/demo/home" "$CH_HOME"
rm -f "$CH_HOME/last-seen.json"
THUB_HOME="$CH_HOME" "$BIN" changes --json | python3 -c 'import json, sys; d = json.load(sys.stdin); sys.exit(0 if d["first_scan"] and not d["items"] else 1)' \
  && ok "first run saves a baseline and reports nothing" || bad "first run did not save a quiet baseline"
THUB_HOME="$CH_HOME" "$BIN" changes --json | python3 -c 'import json, sys; d = json.load(sys.stdin); sys.exit(0 if not d["first_scan"] and not d["items"] else 1)' \
  && ok "rescan with no changes reports nothing" || bad "rescan with no changes reported changes"
python3 - "$CH_HOME" <<'EOF'
import json, sys
home = sys.argv[1]
p = home + "/data/evidence.json"; e = json.load(open(p))
e["system_extensions"].append({"category": "endpoint_security", "enabled": True, "active": True, "team_id": "ZMCG7MLDV9",
                               "bundle_id": "com.northpolesec.santa.daemon", "name": "Santa", "state": "[activated enabled]"})
json.dump(e, open(p, "w"))
p = home + "/data/osquery/demo000001/schedule.json"; s = json.load(open(p))
s.append(dict(s[0], name="pack/compliance/wifi_networks", query="SELECT ssid FROM wifi_networks;"))
json.dump(s, open(p, "w"))
EOF
THUB_HOME="$CH_HOME" "$BIN" changes --json | python3 -c '
import json, sys
items = json.load(sys.stdin)["items"]
found = {(i["kind"], i["change"], i["subject"]) for i in items}
sys.exit(0 if ("tool", "added", "Santa") in found and ("report", "added", "wifi_networks") in found else 1)' \
  && ok "new tool and new osquery report show as added" || bad "added tool or report not reported"
THUB_HOME="$CH_HOME" "$BIN" changes --mark-seen >/dev/null
THUB_HOME="$CH_HOME" "$BIN" changes | grep -q "Nothing changed" \
  && ok "--mark-seen clears the list" || bad "--mark-seen did not clear the list"
echo "› recent scripts and checks from activity logs (issue #1)"
THUB_HOME="$SRC/demo/home" "$BIN" agents --json | python3 -c '
import json, sys
sys.exit(0 if all(t["recent_activity"] is None for t in json.load(sys.stdin)["agents"]) else 1)' \
  && ok "built-in catalogue adds no activity section" || bad "activity shown without an activity_logs entry"
ACT_HOME="$WORK/activity-home"; cp -R "$SRC/demo/home" "$ACT_HOME"; mkdir -p "$ACT_HOME/logs/folder"
cat > "$ACT_HOME/logs/sample.log" <<'LOG'
Mon Dec 07 09:00:00 demo-mac sampletool[101]: Running check Disk encryption status
Tue Dec 08 09:00:00 demo-mac sampletool[102]: Running check Disk encryption status
Tue Dec 08 10:15:00 demo-mac sampletool[103]: Running check Installed browsers
Tue Dec 08 10:15:01 demo-mac sampletool[103]: something unrelated
LOG
echo "Running check Hidden" > "$ACT_HOME/logs/folder/locked.log"; chmod 000 "$ACT_HOME/logs/folder/locked.log"
echo "Running check Not a log" > "$ACT_HOME/logs/folder/notes.txt"
python3 - "$ACT_HOME" "$SRC/catalog/agents.json" <<'PY'
import json, sys
home, src = sys.argv[1], sys.argv[2]
c = json.load(open(src))
for t in c["tools"]:
    if t["id"] == "jamf":
        t["activity_logs"] = [
            {"path": home + "/logs/sample.log", "time_format": "EEE MMM dd HH:mm:ss",
             "pattern": r"^(?<time>\w{3} \w{3} \d{2} \d{2}:\d{2}:\d{2}) \S+ sampletool\[\d+\]: Running check (?<name>.+)$"},
            {"path": home + "/logs/folder", "files": r"\.log$", "pattern": r"Running check (?<name>.+)$"}]
json.dump(c, open(home + "/agents.json", "w"))
PY
THUB_HOME="$ACT_HOME" "$BIN" agents --json | python3 -c '
import json, sys
ra = next(t["recent_activity"] for t in json.load(sys.stdin)["agents"] if t["name"] == "Jamf Pro")
e = {x["name"]: x for x in ra["entries"]}
ok = (list(e) == ["Installed browsers", "Disk encryption status"] and e["Disk encryption status"]["count"] == 2
      and e["Installed browsers"]["last_run"] and "Not a log" not in e
      and ra["unreadable"] and ra["unreadable"][0].endswith("locked.log"))
sys.exit(0 if ok else 1)' \
  && ok "activity log: names, counts, newest first, folder filter, unreadable listed" || bad "activity log parsing wrong"
chmod 600 "$ACT_HOME/logs/folder/locked.log"
python3 - "$ACT_HOME" <<'PY'
import json, sys
home = sys.argv[1]; p = home + "/agents.json"; c = json.load(open(p))
for t in c["tools"]:
    if t["id"] == "jamf":
        t["activity_logs"] = [{"path": home + "/logs/folder", "files": "([unclosed", "pattern": r"Running check (?<name>.+)$"}]
json.dump(c, open(p, "w"))
PY
THUB_HOME="$ACT_HOME" "$BIN" agents --json | python3 -c '
import json, sys
ra = next(t["recent_activity"] for t in json.load(sys.stdin)["agents"] if t["name"] == "Jamf Pro")
sys.exit(0 if ra is None or not ra["entries"] else 1)' \
  && ok "a files pattern that does not compile matches nothing" || bad "invalid files pattern matched files"

echo "› organisation notes (why each tool is there)"
THUB_HOME="$SRC/demo/home" "$BIN" agents --json | python3 -c '
import json, sys
a = json.load(sys.stdin)
notes = {t["name"]: t["organisation_note"] for t in a["agents"]}
ok = (a["organisation"]["name"] == "Example Corp" and notes.get("CrowdStrike Falcon", "").startswith("Protects")
      and notes.get("osquery", "").startswith("Checks") and all(isinstance(v, str) for v in notes.values()))
sys.exit(0 if ok else 1)' \
  && ok "organisation.json adds the organisation and per-tool notes" || bad "organisation notes missing"
THUB_HOME="$SRC/demo/home" "$BIN" agents | grep -q "Why Example Corp runs it" \
  && ok "thub agents shows why the organisation runs each tool" || bad "thub agents does not show organisation notes"
NOORG_HOME="$WORK/no-org-home"; cp -R "$SRC/demo/home" "$NOORG_HOME"; rm -f "$NOORG_HOME/organisation.json"
THUB_HOME="$NOORG_HOME" "$BIN" agents --json | python3 -c '
import json, sys
a = json.load(sys.stdin)
sys.exit(0 if a["organisation"]["name"] == "" and all(t["organisation_note"] == "" for t in a["agents"]) else 1)' \
  && ok "without organisation settings nothing is added" || bad "organisation notes appear without settings"
plutil -lint "$SRC/docs/organisation-profile.mobileconfig" >/dev/null \
  && ok "sample configuration profile is a valid plist" || bad "sample configuration profile is invalid"

echo "› override catalogues with unexpected values do not crash"
ODD_HOME="$WORK/odd-home"; cp -R "$SRC/demo/home" "$ODD_HOME"
python3 - "$ODD_HOME" "$SRC/catalog" <<'PY'
import json, sys
home, cat = sys.argv[1], sys.argv[2]
k = json.load(open(cat + "/tables.json"))
for v in k["tables"].values(): v["level"] = "critical"
json.dump(k, open(home + "/knowledge.json", "w"))
a = json.load(open(cat + "/agents.json"))
for v in a["capabilities"].values(): v["level"] = "High"
json.dump(a, open(home + "/agents.json", "w"))
PY
THUB_HOME="$ODD_HOME" "$BIN" summary >/dev/null 2>&1 && THUB_HOME="$ODD_HOME" "$BIN" agents >/dev/null 2>&1 \
  && ok "unknown level values in override catalogues do not crash" || bad "unknown level values crash thub"

echo "› shared helper folder (issue #2)"
SH_HOME="$WORK/shared-user-home"; mkdir -p "$SH_HOME"
THUB_HOME="$SH_HOME" THUB_SHARED_DIR="$SRC/demo/home/data" "$BIN" reports --json \
  | python3 -c 'import json, sys; sys.exit(0 if json.load(sys.stdin)["reports"] else 1)' \
  && ok "reads osquery reports from the shared helper folder" || bad "shared helper folder not read"
OWN_HOME="$WORK/own-copy-home"; cp -R "$SRC/demo/home" "$OWN_HOME"
OLD_SHARED="$WORK/old-shared"; mkdir -p "$OLD_SHARED"; echo 1 > "$OLD_SHARED/collected_at"
THUB_HOME="$OWN_HOME" THUB_SHARED_DIR="$OLD_SHARED" "$BIN" reports --json \
  | python3 -c 'import json, sys; sys.exit(0 if json.load(sys.stdin)["reports"] else 1)' \
  && ok "a newer copy from Unlock osquery wins over an older shared copy" || bad "older shared copy was preferred"
HELPER_PKG="$SRC/dist/TransparencyHub-Helper-$VERSION.pkg"
if [ -f "$HELPER_PKG" ]; then
  PAYLOAD="$(pkgutil --payload-files "$HELPER_PKG" | grep -v '^\.$' | sort | tr '\n' ' ')"
  [ "$PAYLOAD" = "./Library ./Library/LaunchDaemons ./Library/LaunchDaemons/io.github.adambaali.transparency-hub.collector.plist " ] \
    && ok "helper pkg installs only the LaunchDaemon plist" || bad "unexpected helper pkg payload: $PAYLOAD"
fi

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
