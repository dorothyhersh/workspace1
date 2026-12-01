#!/usr/bin/env bash
# Runs while the emulator is booted. Installs base.apk + split APKs,
# verifies the install, launches the app and takes a screenshot.
set -uo pipefail

APK_DIR="${APK_DIR:-${RUNNER_TEMP:-/tmp}/bluesky-apk}"
PACKAGE_NAME="${PACKAGE_NAME:-xyz.blueskyweb.app}"
OUT="${OUT:-screenshots}"
mkdir -p "$OUT"

fail() { echo "ERROR: $*"; exit 1; }
prop() { adb shell getprop "$1" 2>/dev/null | tr -d '\r'; }

echo "== Waiting for emulator =="
timeout 180 adb wait-for-device || fail "no device"
ready=0
for _ in $(seq 1 90); do
  if [ "$(prop sys.boot_completed)" = "1" ] && adb shell pm path android >/dev/null 2>&1; then
    ready=1; break
  fi
  sleep 2
done
[ "$ready" = "1" ] || fail "Android / package manager not ready"

BASE="$(find "$APK_DIR" -type f -name base.apk 2>/dev/null | head -n1)"
[ -n "$BASE" ] || fail "base.apk not found under $APK_DIR"
SRC="$(dirname "$BASE")"

if [ -f "$SRC/version.txt" ]; then
  echo "== version.txt =="
  cat "$SRC/version.txt"; echo
fi

APKS=("$BASE")
for f in "$SRC"/split_*.apk; do
  [ -f "$f" ] && APKS+=("$f")
done
echo "== APKs to install =="
printf '  %s\n' "${APKS[@]}"

# Make sure the emulator supports the CPU type of the native split
ABIS="$(prop ro.product.cpu.abilist)"
echo "Android $(prop ro.build.version.release) (API $(prop ro.build.version.sdk)), ABIs: $ABIS"
for pair in armeabi_v7a:armeabi-v7a arm64_v8a:arm64-v8a x86_64:x86_64 x86:x86; do
  file="$SRC/split_config.${pair%%:*}.apk"
  abi="${pair##*:}"
  if [ -f "$file" ] && ! echo ",$ABIS," | grep -q ",$abi,"; then
    fail "APK needs $abi but this emulator only supports: $ABIS (use api-level 30, google_apis)"
  fi
done

# Skip Play Protect verification for adb installs
adb shell settings put global verifier_verify_adb_installs 0 || true

OK=0
for attempt in 1 2 3; do
  echo "== Install attempt $attempt =="
  RESULT="$(timeout 600 adb install-multiple -r -g "${APKS[@]}" 2>&1)"
  RC=$?
  echo "$RESULT"
  if [ "$RC" = "0" ] && echo "$RESULT" | grep -q "Success"; then OK=1; break; fi
  sleep 15
done
[ "$OK" = "1" ] || fail "installation failed"

adb shell pm path "$PACKAGE_NAME" || fail "installed, but package $PACKAGE_NAME not found"
adb shell dumpsys package "$PACKAGE_NAME" | tr -d '\r' | grep -E 'versionName|versionCode|primaryCpuAbi' \
  | tee "$OUT/app_version.txt"

echo "== Launching $PACKAGE_NAME =="
adb logcat -c || true
adb shell input keyevent KEYCODE_WAKEUP
adb shell monkey -p "$PACKAGE_NAME" -c android.intent.category.LAUNCHER 1 || fail "could not launch app"
sleep 30
adb exec-out screencap -p > "$OUT/09_app_launched.png"

if [ -z "$(adb shell pidof "$PACKAGE_NAME" | tr -d '\r')" ]; then
  adb logcat -d | grep -E -A30 'FATAL EXCEPTION|Fatal signal' | tail -n 80 | tee "$OUT/app_crash_log.txt"
  fail "app installed but is not running after launch (see app_crash_log.txt)"
fi

echo "SUCCESS: $PACKAGE_NAME installed and running"
