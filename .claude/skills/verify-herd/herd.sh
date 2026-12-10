#!/usr/bin/env bash
# Drive Herd on a connected Android phone or emulator, for verification. See SKILL.md next to this
# file. Run with no arguments for the command list.
set -euo pipefail

PKG=app.herd
COMPONENT=app.herd/app.herd.android.MainActivity
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
APK="$ROOT/androidApp/build/outputs/apk/debug/androidApp-debug.apk"
STATE="$ROOT/.verify-herd"
RUN_FILE="$STATE/current-run"
DEVICE_UI=/sdcard/herd-verify-ui.xml

die() { echo "herd.sh: $*" >&2; exit 1; }

usage() {
  cat <<'EOF'
herd.sh doctor                   Read-only: is there a device, and is Herd on it worth driving?
herd.sh launch [--fresh]         Build, install, grant permissions, start Herd, wait until usable.
                                 --fresh wipes Herd's data first (emulators, or HERD_VERIFY_ALLOW_RESET=1).
herd.sh geo <lon> <lat>          Emulator only: set the GPS fix.
herd.sh ui [name]                Save the screen's UI tree as evidence and list its labels.
herd.sh wait <label> [seconds]   Wait until a label is on screen (default 30 s).
herd.sh tap <label> [n]          Tap the element with this text or description (the nth if several).
                                 A label is exact text, "Prefix*", "*part*", or class:<Class> (class:EditText).
herd.sh tapxy <x> <y>            Tap the screen at pixels x, y (the map, a slider's end).
herd.sh type <text>              Type into the focused field.
herd.sh key <name>               Press a key: ENTER, BACK, ...
herd.sh longpress <x> <y>        Long-press the screen (map) at pixels x, y. "center" for the middle.
herd.sh shot <name>              Screenshot into the evidence folder.
herd.sh log <name>               Herd's logcat into the evidence folder.
herd.sh db <name>                Copy Herd's database (herd.db) into the evidence folder.
herd.sh sql <name> <query>       Query a database copied with 'db'.
herd.sh cleanup                  Stop Herd and remove scratch files. Evidence stays.
EOF
}

ADB_BIN=""
adb() {
  if [[ -z "$ADB_BIN" ]]; then
    # type -P, not command -v: command -v finds this function and it would call itself forever.
    if [[ -n "${ADB:-}" ]]; then ADB_BIN="$ADB"
    elif type -P adb >/dev/null 2>&1; then ADB_BIN="$(type -P adb)"
    else
      local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
      [[ -z "$sdk" && -f "$ROOT/local.properties" ]] && sdk="$(sed -n 's/^sdk\.dir=//p' "$ROOT/local.properties")"
      [[ -n "$sdk" && -x "$sdk/platform-tools/adb" ]] || die "adb not found: put platform-tools on PATH or set ANDROID_HOME"
      ADB_BIN="$sdk/platform-tools/adb"
    fi
  fi
  "$ADB_BIN" "$@"
}

# Pick the one device to drive, and point every adb call at it.
need_device() {
  if [[ -z "${ANDROID_SERIAL:-}" ]]; then
    local devices count
    devices="$(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }')"
    count="$(printf '%s\n' "$devices" | grep -c . || true)"
    [[ "$count" == 1 ]] || die "need exactly one connected device or emulator, found $count. Set ANDROID_SERIAL to pick one."
    export ANDROID_SERIAL="$devices"
  fi
  [[ "$(adb get-state 2>/dev/null)" == device ]] || die "device $ANDROID_SERIAL is not ready (adb get-state)"
}

is_emulator() { [[ "$ANDROID_SERIAL" == emulator-* || "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]; }

sdk_level() { adb shell getprop ro.build.version.sdk | tr -d '\r'; }

evidence_dir() {
  [[ -f "$RUN_FILE" ]] || die "no verification run: start one with 'herd.sh launch'"
  cat "$RUN_FILE"
}

# Save the UI tree to $1. uiautomator waits for the screen to settle and gives up while something
# animates every frame (the map during a simulated drive), so retry a few times.
dump_ui() {
  local out="$1" attempt
  for attempt in 1 2 3 4 5; do
    if adb shell uiautomator dump "$DEVICE_UI" 2>/dev/null | grep -q "dumped to"; then
      adb exec-out cat "$DEVICE_UI" > "$out"
      return 0
    fi
    sleep 1
  done
  die "uiautomator couldn't capture the screen (it never went idle). Use 'herd.sh shot' for proof while the map animates."
}

# The UI tree's labelled elements, and the tap target for a label. $1 = xml, $2 = mode, $3 = label, $4 = index.
ui_query() {
  python3 - "$@" <<'PY'
import sys, xml.etree.ElementTree as ET
path, mode = sys.argv[1], sys.argv[2]
label = sys.argv[3] if len(sys.argv) > 3 else ""
index = int(sys.argv[4]) if len(sys.argv) > 4 and sys.argv[4] else None
nodes = []
def walk(node, tappable):
    here = tappable or node.get("clickable") == "true"
    nodes.append((node, here))
    for child in node:
        walk(child, here)
for child in ET.parse(path).getroot():
    walk(child, False)
def center(node):
    a, b = node.get("bounds", "[0,0][0,0]").strip("[]").split("][")
    (x1, y1), (x2, y2) = map(int, a.split(",")), map(int, b.split(","))
    return (x1 + x2) // 2, (y1 + y2) // 2
def matches(node):
    if label.startswith("class:"):
        return node.get("class", "").endswith(label[len("class:"):])
    names = [n for n in (node.get("text") or "", node.get("content-desc") or "") if n]
    if len(label) > 2 and label.startswith("*") and label.endswith("*"):
        return any(label[1:-1] in n for n in names)
    if label.endswith("*"):
        return any(n.startswith(label[:-1]) for n in names)
    return label in names
if mode == "list":
    for node, tappable in nodes:
        text, desc = node.get("text") or "", node.get("content-desc") or ""
        if text or desc or node.get("class") == "android.widget.EditText":
            kind = node.get("class", "").rsplit(".", 1)[-1]
            shown = " | ".join(x for x in (repr(text) if text else "", f"desc={desc!r}" if desc else "") if x)
            print(f"{kind:<12} {'tap ' if tappable else '    '}{shown or '(empty)'}  {node.get('bounds')}")
    sys.exit(0)
found = [(n, t) for n, t in nodes if matches(n)]
if mode == "has":
    sys.exit(0 if found else 1)
tappable = [n for n, t in found if t] or [n for n, t in found]
if not tappable:
    sys.exit(f"nothing labelled {label!r} on screen")
if index is None and len(tappable) > 1:
    listing = "\n".join(f"  {i + 1}: {n.get('class')} {n.get('bounds')}" for i, n in enumerate(tappable))
    sys.exit(f"{len(tappable)} elements labelled {label!r}; pass which one:\n{listing}")
pick = tappable[(index or 1) - 1]
print(*center(pick))
PY
}

cmd_doctor() {
  need_device
  local sdk model path installed_sha local_sha flags
  sdk="$(sdk_level)"; model="$(adb shell getprop ro.product.model | tr -d '\r')"
  echo "device:      $ANDROID_SERIAL ($model, Android API $sdk)$(is_emulator && echo ', emulator' || echo ', physical: --fresh refused unless HERD_VERIFY_ALLOW_RESET=1')"
  (( sdk >= 25 )) || echo "PROBLEM:     Herd needs API 25 or newer"
  path="$(adb shell pm path "$PKG" 2>/dev/null | sed -n 's/^package://p' | tr -d '\r' | head -1)"
  if [[ -z "$path" ]]; then echo "PROBLEM:     Herd ($PKG) is not installed. Run 'herd.sh launch'."; return 1; fi
  flags="$(adb shell dumpsys package "$PKG")"
  echo "version:     $(grep -m1 -o 'versionName=[^ ]*' <<<"$flags")"
  grep -q 'DEBUGGABLE' <<<"$flags" && echo "debuggable:  yes" || echo "PROBLEM:     not a debug build (no Simulate button, no 'herd.sh db')"
  grep -q 'ACCESS_FINE_LOCATION: granted=true' <<<"$flags" && echo "location:    granted" || echo "PROBLEM:     location permission not granted. Run 'herd.sh launch'."
  installed_sha="$(adb shell sha256sum "$path" 2>/dev/null | awk '{ print $1 }')"
  if [[ -f "$APK" ]]; then
    local_sha="$(sha256sum "$APK" 2>/dev/null | awk '{ print $1 }' || shasum -a 256 "$APK" | awk '{ print $1 }')"
    [[ "$installed_sha" == "$local_sha" ]] && echo "build:       installed APK is this checkout's build" \
      || echo "PROBLEM:     installed APK differs from $APK. Run 'herd.sh launch' to install this checkout's build."
  else
    echo "build:       no local APK yet (run 'herd.sh launch')"
  fi
  local pid; pid="$(adb shell pidof "$PKG" | tr -d '\r' || true)"
  if [[ -n "$pid" ]]; then echo "running:     yes (pid $pid)"; else echo "running:     no"; fi
  echo "evidence:    $( [[ -f "$RUN_FILE" ]] && cat "$RUN_FILE" || echo 'no run started')"
}

cmd_launch() {
  local fresh=0
  [[ "${1:-}" == --fresh ]] && fresh=1
  need_device
  if (( fresh )) && ! is_emulator && [[ "${HERD_VERIFY_ALLOW_RESET:-}" != 1 ]]; then
    die "--fresh wipes Herd's saved routes and recents. Refused on a physical device; set HERD_VERIFY_ALLOW_RESET=1 if this phone is only for testing."
  fi
  (cd "$ROOT" && ./gradlew :androidApp:assembleDebug -q) || die "build failed"
  [[ -f "$APK" ]] || die "no APK at $APK after the build"
  if (( fresh )); then adb shell pm clear "$PKG" >/dev/null 2>&1 || true; fi
  adb install -r "$APK" >/dev/null || die "install failed. A build signed with a different key installed? See Gotchas in SKILL.md."
  adb shell pm grant "$PKG" android.permission.ACCESS_FINE_LOCATION
  adb shell pm grant "$PKG" android.permission.ACCESS_COARSE_LOCATION
  if (( "$(sdk_level)" >= 33 )); then adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS; fi

  local dir="$STATE/evidence/$(date -u +%Y%m%dT%H%M%SZ)-$ANDROID_SERIAL"
  mkdir -p "$dir"
  echo "$dir" > "$RUN_FILE"
  {
    echo "commit:  $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet || echo ' (uncommitted changes)')"
    echo "apk:     $(sha256sum "$APK" 2>/dev/null | awk '{ print $1 }' || shasum -a 256 "$APK" | awk '{ print $1 }')"
    echo "device:  $ANDROID_SERIAL, $(adb shell getprop ro.product.model | tr -d '\r'), API $(sdk_level)"
    echo "fresh:   $fresh"
  } > "$dir/run.txt"

  adb shell am force-stop "$PKG"
  adb shell am start -W -n "$COMPONENT" > "$dir/launch.txt"
  # Usable, not just started: the search field is on screen.
  local waited=0
  until dump_ui "$dir/.ready.xml" 2>/dev/null && grep -q 'class="android.widget.EditText"' "$dir/.ready.xml"; do
    (( waited++ < 30 )) || die "Herd started but the search field never appeared. Check 'herd.sh shot launch-stuck'."
    sleep 1
  done
  rm -f "$dir/.ready.xml"
  echo "Herd is up. Evidence goes to $dir"
}

cmd_geo() {
  need_device
  [[ $# == 2 ]] || die "usage: herd.sh geo <lon> <lat>"
  is_emulator || die "geo only works on an emulator. On a phone, use its real position (or a mock-location app)."
  adb emu geo fix "$1" "$2" >/dev/null
  echo "GPS fix set to lon $1, lat $2"
}

cmd_ui() {
  need_device
  local dir; dir="$(evidence_dir)"
  local out="$dir/ui-${1:-$(date -u +%H%M%S)}.xml"
  dump_ui "$out"
  ui_query "$out" list
  echo "(saved $out)"
}

cmd_wait() {
  need_device
  [[ $# -ge 1 ]] || die "usage: herd.sh wait <label> [seconds]"
  local label="$1" limit="${2:-30}" waited=0 tmp
  tmp="$(mktemp)"
  until dump_ui "$tmp" 2>/dev/null && ui_query "$tmp" has "$label"; do
    (( waited++ < limit )) || { rm -f "$tmp"; die "'$label' didn't appear within ${limit}s"; }
    sleep 1
  done
  rm -f "$tmp"
  echo "on screen: $label"
}

cmd_tap() {
  need_device
  [[ $# -ge 1 ]] || die "usage: herd.sh tap <label> [n]"
  local tmp xy
  tmp="$(mktemp)"
  dump_ui "$tmp"
  xy="$(ui_query "$tmp" tap "$1" "${2:-}")" || { rm -f "$tmp"; exit 1; }
  rm -f "$tmp"
  # shellcheck disable=SC2086
  adb shell input tap $xy
  echo "tapped '$1' at $xy"
}

cmd_tapxy() {
  need_device
  [[ $# == 2 ]] || die "usage: herd.sh tapxy <x> <y>"
  adb shell input tap "$1" "$2"
  echo "tapped $1, $2"
}

cmd_type() {
  need_device
  [[ $# == 1 ]] || die "usage: herd.sh type <text>"
  # 'input text' takes %s for a space; quote the rest for the device's shell.
  local escaped="${1// /%s}"
  escaped="${escaped//\'/\'\\\'\'}"
  adb shell "input text '$escaped'"
}

cmd_key() {
  need_device
  [[ $# == 1 ]] || die "usage: herd.sh key <name>"
  adb shell input keyevent "KEYCODE_${1#KEYCODE_}"
}

cmd_longpress() {
  need_device
  local x y
  if [[ "${1:-}" == center ]]; then
    read -r x y < <(adb shell wm size | tail -1 | sed -E 's/.*: ([0-9]+)x([0-9]+).*/\1 \2/' | awk '{ print int($1 / 2), int($2 / 2) }')
  else
    [[ $# == 2 ]] || die "usage: herd.sh longpress <x> <y> | center"
    x="$1"; y="$2"
  fi
  adb shell input swipe "$x" "$y" "$x" "$y" 1200
  echo "long-pressed $x, $y"
}

cmd_shot() {
  need_device
  [[ $# == 1 ]] || die "usage: herd.sh shot <name>"
  local out; out="$(evidence_dir)/$1.png"
  adb exec-out screencap -p > "$out"
  echo "saved $out"
}

cmd_log() {
  need_device
  [[ $# == 1 ]] || die "usage: herd.sh log <name>"
  local out pid
  out="$(evidence_dir)/$1.log"
  pid="$(adb shell pidof "$PKG" | tr -d '\r' || true)"
  if [[ -n "$pid" ]]; then adb logcat -d --pid="$pid" > "$out"; else adb logcat -d -t 2000 > "$out"; fi
  echo "saved $out"
}

cmd_db() {
  need_device
  [[ $# == 1 ]] || die "usage: herd.sh db <name>"
  local out; out="$(evidence_dir)/$1"
  mkdir -p "$out"
  # Recent writes can still sit in the write-ahead log; copy it so the copy has them.
  local file
  for file in herd.db herd.db-wal herd.db-shm; do
    adb exec-out run-as "$PKG" cat "databases/$file" > "$out/$file" 2>/dev/null || true
    [[ -s "$out/$file" ]] || rm -f "$out/$file"
  done
  [[ -f "$out/herd.db" ]] || die "couldn't read herd.db (not a debug build, or Herd never opened its database)"
  echo "saved $out/herd.db"
}

cmd_sql() {
  [[ $# == 2 ]] || die "usage: herd.sh sql <name> <query>"
  local db; db="$(evidence_dir)/$1/herd.db"
  [[ -f "$db" ]] || die "no database copy named '$1': run 'herd.sh db $1' first"
  python3 - "$db" "$2" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
for row in con.execute(sys.argv[2]):
    print(" | ".join("" if v is None else str(v) for v in row))
PY
}

cmd_cleanup() {
  need_device
  adb shell am force-stop "$PKG" || true
  adb shell rm -f "$DEVICE_UI" || true
  if [[ -f "$RUN_FILE" ]]; then
    echo "evidence kept in $(cat "$RUN_FILE")"
    rm -f "$RUN_FILE"
  fi
}

command="${1:-}"
[[ $# -gt 0 ]] && shift
case "$command" in
  doctor | launch | geo | ui | wait | tap | tapxy | type | key | longpress | shot | log | db | sql | cleanup) "cmd_$command" "$@" ;;
  "" | -h | --help | help) usage ;;
  *) usage; die "unknown command: $command" ;;
esac
