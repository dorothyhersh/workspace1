name: Emulator Screenshots - Device Profile Spoof

on:
  push:
    branches: [ main ]
  workflow_dispatch:
    inputs:
      device:
        description: "Device to spoof"
        type: choice
        default: "Infinix Smart 8 Plus"
        options:
          - "Infinix Smart 8 Plus"
          - "Infinix Hot 40 Pro"
          - "Infinix Note 30"
          - "Samsung Galaxy S24 Ultra"
          - "Samsung Galaxy S23"
          - "Samsung Galaxy A54 5G"
          - "Samsung Galaxy A15"
          - "Samsung Galaxy M34 5G"
          - "vivo V29"
          - "vivo V27"
          - "vivo Y36"
          - "vivo Y27"
          - "vivo X90 Pro"
      build_number:
        description: "Optional: override Build number (leave empty to use the preset; avoid | and &)"
        required: false
        default: ""

jobs:
  emulator-screenshots:
    runs-on: ubuntu-latest
    timeout-minutes: 60
    env:
      CHOICE: ${{ github.event.inputs.device || 'Infinix Smart 8 Plus' }}
      BUILD_OVERRIDE: ${{ github.event.inputs.build_number }}

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Download Bluesky APK zip from MEGA
        env:
          APK_MEGA_FILE: blueskyapk/bluesky-backup.zip
          RCLONE_CONF_CONTENT: ${{ secrets.RCLONE_CONF }}
        run: timeout 1000 bash scripts/bluesky/download-apk.sh

      - name: Resolve device profile
        run: |
          # fields: marketing name|model|brand|manufacturer|build number|product name|device codename|width|height|density
          # NOTE: model codes / build strings are plausible presets, not verified factory values.
          case "$CHOICE" in
            "Infinix Smart 8 Plus")     P="Infinix Smart 8 Plus|Infinix Smart 8 Plus|Infinix|INFINIX|X6526-H894A-U-GL-240115V1|X6526-GL|Infinix-X6526|720|1612|270" ;;
            "Infinix Hot 40 Pro")       P="Infinix Hot 40 Pro|Infinix Hot 40 Pro|Infinix|INFINIX|X6837-H8917ABCD-U-GL-240102V1|X6837-GL|Infinix-X6837|1080|2460|400" ;;
            "Infinix Note 30")          P="Infinix Note 30|Infinix Note 30|Infinix|INFINIX|X6833B-H8915-U-GL-231010V1|X6833B-GL|Infinix-X6833B|1080|2460|400" ;;
            "Samsung Galaxy S24 Ultra") P="Galaxy S24 Ultra|SM-S928B|samsung|samsung|UP1A.231005.007.S928BXXU1AXBA|e3qxxx|e3q|1080|2340|420" ;;
            "Samsung Galaxy S23")       P="Galaxy S23|SM-S911B|samsung|samsung|TP1A.220624.014.S911BXXU2BWLA|dm1qxxx|dm1q|1080|2340|420" ;;
            "Samsung Galaxy A54 5G")    P="Galaxy A54 5G|SM-A546E|samsung|samsung|TP1A.220624.014.A546EXXU5CXA1|a54xnsxx|a54x|1080|2340|400" ;;
            "Samsung Galaxy A15")       P="Galaxy A15|SM-A155F|samsung|samsung|UP1A.231005.007.A155FXXU2AXB1|a15xx|a15|1080|2340|400" ;;
            "Samsung Galaxy M34 5G")    P="Galaxy M34 5G|SM-M346B|samsung|samsung|TP1A.220624.014.M346BXXU3AWK1|m34xnsxx|m34x|1080|2340|400" ;;
            "vivo V29")                 P="vivo V29|V2250|vivo|vivo|V2250_A_1.9.12.1|V2250|V2250|1080|2400|400" ;;
            "vivo V27")                 P="vivo V27|V2231|vivo|vivo|V2231_A_1.8.6.3|V2231|V2231|1080|2400|400" ;;
            "vivo Y36")                 P="vivo Y36|V2247|vivo|vivo|V2247_A_1.5.10.2|V2247|V2247|1080|2408|400" ;;
            "vivo Y27")                 P="vivo Y27|V2249|vivo|vivo|V2249_A_1.4.8.1|V2249|V2249|1080|2388|400" ;;
            "vivo X90 Pro")             P="vivo X90 Pro|V2242|vivo|vivo|V2242_A_1.9.7.4|V2242|V2242|1080|2400|420" ;;
            *) echo "Unknown device: $CHOICE"; exit 1 ;;
          esac
          IFS='|' read -r MARKET MODEL BRAND MANUF BUILD PNAME CODE W H D <<< "$P"
          if [ -n "${BUILD_OVERRIDE:-}" ]; then BUILD="$BUILD_OVERRIDE"; fi
          {
            echo "DEVICE_MARKET=$MARKET"
            echo "DEVICE_MODEL=$MODEL"
            echo "DEVICE_BRAND=$BRAND"
            echo "DEVICE_MANUF=$MANUF"
            echo "DEVICE_BUILD=$BUILD"
            echo "DEVICE_PNAME=$PNAME"
            echo "DEVICE_CODE=$CODE"
            echo "SCREEN_W=$W"
            echo "SCREEN_H=$H"
            echo "SCREEN_DPI=$D"
            echo "SWIPE_X=$((W/2))"
            echo "SWIPE_Y1=$((H*80/100))"
            echo "SWIPE_Y2=$((H*30/100))"
          } >> "$GITHUB_ENV"
          echo "Selected: $CHOICE -> $P (build: $BUILD)"

      - name: Enable KVM
        run: |
          echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
          sudo udevadm control --reload-rules
          sudo udevadm trigger --name-match=kvm

      - name: Install Python deps for DevTools capture
        run: pip install websocket-client

      - name: Create helper scripts
        run: |
          mkdir -p scripts

          # ---------- AVD hardware identity (replaces Pixel/Google labels in AVD config) ----------
          cat > scripts/patch-avd.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail
          CFG="$HOME/.android/avd/test.avd/config.ini"
          [ -f "$CFG" ] || { echo "AVD config not found: $CFG"; exit 0; }
          setkey() {
            if grep -q "^$1=" "$CFG"; then sed -i "s|^$1=.*|$1=$2|" "$CFG"; else echo "$1=$2" >> "$CFG"; fi
          }
          setkey hw.device.manufacturer "$DEVICE_MANUF"
          setkey hw.device.name "$DEVICE_MARKET"
          setkey hw.lcd.width "$SCREEN_W"
          setkey hw.lcd.height "$SCREEN_H"
          setkey hw.lcd.density "$SCREEN_DPI"
          echo "== Patched AVD config =="
          grep -E '^(hw.device|hw.lcd)' "$CFG"
          SCRIPT

          # ---------- build.prop spoof ----------
          cat > scripts/set-model.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail

          MODEL="${1:-Infinix Smart 8 Plus}"
          BRAND="${2:-Infinix}"
          MANUF="${3:-INFINIX}"
          BUILD="${4:-X6526-H894A-U-GL-240115V1}"
          PNAME="${5:-X6526-GL}"
          CODE="${6:-Infinix-X6526}"
          MARKET="${7:-$MODEL}"
          # Match the fingerprint to the Android version actually running
          REL=$(adb shell getprop ro.build.version.release | tr -d '\r')
          BID=$(adb shell getprop ro.build.id | tr -d '\r')
          FP="${BRAND}/${PNAME}/${CODE}:${REL}/${BID}/${BUILD}:user/release-keys"

          wait_boot() {
            sleep 5
            adb wait-for-device
            local n=0
            until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
              sleep 2; n=$((n+1)); [ "$n" -gt 120 ] && { echo "boot timeout"; return 1; }
            done
            sleep 5
          }

          echo "== Patching: $MARKET / $MODEL / $BRAND / $MANUF / build $BUILD / $PNAME / $CODE =="

          # Runs on the device as root. Finds every build.prop on every partition.
          cat > /tmp/patch.sh <<EOF
          for f in \$(find /system /system_ext /product /vendor /odm -maxdepth 3 -type f -name build.prop 2>/dev/null); do
            sed -i -E \\
              -e 's|^(ro\.product\.([a-z_]+\.)?model)=.*|\1=${MODEL}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?brand)=.*|\1=${BRAND}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?manufacturer)=.*|\1=${MANUF}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?name)=.*|\1=${PNAME}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?device)=.*|\1=${CODE}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?marketname)=.*|\1=${MARKET}|' \\
              -e 's|^(ro\.build\.display\.id)=.*|\1=${BUILD}|' \\
              -e 's|^(ro\.build\.fingerprint)=.*|\1=${FP}|' \\
              -e 's|^(ro\.build\.description)=.*|\1=${PNAME}-user ${REL} ${BID} ${BUILD} release-keys|' \\
              "\$f"
            grep -H -E '^ro\.product\.([a-z_]+\.)?(model|brand|manufacturer|name|device|marketname)=|^ro\.build\.(display\.id|fingerprint)=' "\$f"
          done
          grep -q '^ro\.product\.marketname=' /system/build.prop || echo "ro.product.marketname=${MARKET}" >> /system/build.prop
          echo "source_order: \$(getprop ro.product.property_source_order)"
          EOF

          adb root; sleep 3
          adb disable-verity
          adb reboot; wait_boot || exit 1
          adb root; sleep 3
          adb remount || { echo "remount failed"; exit 1; }

          adb push /tmp/patch.sh /data/local/tmp/patch.sh
          echo "== Files patched =="
          adb shell sh /data/local/tmp/patch.sh

          adb reboot; wait_boot || exit 1

          echo "== Result =="
          adb shell getprop ro.product.model
          adb shell getprop ro.product.brand
          adb shell getprop ro.product.manufacturer
          adb shell getprop ro.product.name
          adb shell getprop ro.product.device
          adb shell getprop ro.build.display.id
          adb shell getprop ro.build.fingerprint
          SCRIPT

          # ---------- Chrome + deviceinfo.me ----------
          cat > scripts/chrome-deviceinfo.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail

          URL="https://www.deviceinfo.me/"
          OUT="screenshots"
          SX="${SWIPE_X:-360}"; SY1="${SWIPE_Y1:-1300}"; SY2="${SWIPE_Y2:-500}"
          mkdir -p "$OUT"

          PKG=""
          for p in com.android.chrome org.chromium.chrome com.chrome.beta; do
            if adb shell pm list packages "$p" | tr -d '\r' | grep -q "package:$p$"; then PKG="$p"; break; fi
          done
          if [ -z "$PKG" ]; then
            echo "Chrome is not installed in this system image. Browser-like packages:"
            adb shell pm list packages | grep -i -E 'chrome|browser|webview'
            exit 1
          fi
          echo "Using Chrome package: $PKG"

          # Don't let ANR / crash dialogs cover Chrome on the slow emulator
          adb shell settings put global hide_error_dialogs 1

          # Skip first-run screens (works on userdebug emulator images)
          adb shell "echo '_ --no-first-run --disable-fre --no-default-browser-check --disable-notifications' > /data/local/tmp/chrome-command-line"
          adb shell chmod 755 /data/local/tmp/chrome-command-line
          adb shell am force-stop "$PKG"
          adb shell pm clear "$PKG"

          adb shell input keyevent KEYCODE_WAKEUP
          adb shell am start -a android.intent.action.VIEW -d "$URL" -p "$PKG"
          sleep 25
          adb exec-out screencap -p > "$OUT/07_chrome_deviceinfo_viewport.png"

          echo "Chrome pid(s): $(adb shell pidof "$PKG" | tr -d '\r')"

          # Find the real DevTools socket name instead of assuming it
          SOCK=""
          for i in $(seq 1 30); do
            ALL=$(adb shell cat /proc/net/unix | tr -d '\r' | grep -o '@[A-Za-z_]*devtools_remote[A-Za-z_0-9]*' | sort -u)
            SOCK=$(echo "$ALL" | grep '^@chrome' | head -n1)
            [ -z "$SOCK" ] && SOCK=$(echo "$ALL" | head -n1)
            [ -n "$SOCK" ] && break
            sleep 2
          done
          echo "DevTools socket: ${SOCK:-<none found>}"

          OK=0
          if [ -n "$SOCK" ]; then
            adb forward tcp:9222 "localabstract:${SOCK#@}"
            python3 scripts/devtools_fullpage.py "$OUT" && OK=1
            adb forward --remove tcp:9222 || true
          else
            echo "--- recent Chrome-related logcat ---"
            adb logcat -d | grep -i -E 'chrome|AndroidRuntime|FATAL|ANR' | tail -n 60
          fi

          if [ "$OK" != "1" ]; then
            echo "DevTools capture failed - falling back to scrolled screenshots"
            adb shell am start -a android.intent.action.VIEW -d "$URL" -p "$PKG"
            sleep 20
            for i in 1 2 3 4 5 6 7 8 9 10; do
              adb exec-out screencap -p > "$OUT/08_deviceinfo_scroll_$(printf '%02d' "$i").png"
              adb shell input swipe "$SX" "$SY1" "$SX" "$SY2" 500
              sleep 2
            done
          fi
          SCRIPT
          chmod +x scripts/*.sh

          cat > scripts/devtools_fullpage.py <<'PY'
          import base64
          import json
          import sys
          import time
          import urllib.request

          from websocket import create_connection

          OUT = sys.argv[1] if len(sys.argv) > 1 else "screenshots"
          CHUNK_CSS_PX = 6000
          MAX_CSS_PX = 60000
          SCALE = 1.5

          tabs = []
          for _ in range(15):
              try:
                  tabs = json.load(urllib.request.urlopen("http://127.0.0.1:9222/json", timeout=10))
                  if tabs:
                      break
              except Exception as e:
                  print("waiting for devtools:", e)
              time.sleep(2)

          pages = [t for t in tabs if t.get("type") == "page"]
          page = next((t for t in pages if "deviceinfo" in t.get("url", "")), None) or (pages[0] if pages else None)
          if not page:
              sys.exit("no page tab found")
          print("Attaching to:", page.get("url"))

          ws = create_connection(page["webSocketDebuggerUrl"], suppress_origin=True, timeout=90)
          _id = 0


          def call(method, **params):
              global _id
              _id += 1
              ws.send(json.dumps({"id": _id, "method": method, "params": params}))
              while True:
                  msg = json.loads(ws.recv())
                  if msg.get("id") == _id:
                      if "error" in msg:
                          raise RuntimeError(msg["error"])
                      return msg["result"]


          def js(expr):
              r = call("Runtime.evaluate", expression=expr, returnByValue=True, awaitPromise=True)
              return r.get("result", {}).get("value")


          for _ in range(60):
              if js("document.readyState") == "complete":
                  break
              time.sleep(1)
          time.sleep(20)

          height = js("document.documentElement.scrollHeight") or 0
          y = 0
          while y < height:
              js(f"window.scrollTo(0, {y})")
              time.sleep(0.7)
              y += 500
              height = js("document.documentElement.scrollHeight") or height
          time.sleep(5)
          js("window.scrollTo(0, 0)")
          time.sleep(2)

          text = js("document.body.innerText") or ""
          with open(f"{OUT}/deviceinfo_text.txt", "w", encoding="utf-8") as f:
              f.write(text)

          metrics = call("Page.getLayoutMetrics")
          size = metrics.get("cssContentSize") or metrics["contentSize"]
          width = int(size["width"])
          total = min(int(size["height"]), MAX_CSS_PX)
          print(f"Page size (css px): {width} x {size['height']}")

          parts = []
          top = 0
          while top < total:
              h = min(CHUNK_CSS_PX, total - top)
              r = call(
                  "Page.captureScreenshot",
                  format="png",
                  fromSurface=True,
                  captureBeyondViewport=True,
                  clip={"x": 0, "y": top, "width": width, "height": h, "scale": SCALE},
              )
              parts.append(base64.b64decode(r["data"]))
              top += h

          if len(parts) == 1:
              with open(f"{OUT}/08_deviceinfo_full_page.png", "wb") as f:
                  f.write(parts[0])
          else:
              for i, data in enumerate(parts, 1):
                  with open(f"{OUT}/08_deviceinfo_full_page_part{i:02d}.png", "wb") as f:
                      f.write(data)
          print(f"Saved {len(parts)} full-page screenshot file(s)")
          ws.close()
          PY

      - name: Start Emulator + Take Screenshots + Install APK
        uses: reactivecircus/android-emulator-runner@v2
        env:
          PACKAGE_NAME: xyz.blueskyweb.app
        with:
          # API 30 google_apis can run 32-bit ARM (armeabi-v7a) APKs on x86_64
          api-level: 30
          target: google_apis
          arch: x86_64
          profile: pixel_6
          ram-size: 4096M
          disk-size: 8G
          cores: 2
          pre-emulator-launch-script: |
            bash scripts/patch-avd.sh
          emulator-options: -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -no-snapshot -no-metrics -writable-system
          disable-animations: true
          script: |
            mkdir -p screenshots
            bash scripts/set-model.sh "$DEVICE_MODEL" "$DEVICE_BRAND" "$DEVICE_MANUF" "$DEVICE_BUILD" "$DEVICE_PNAME" "$DEVICE_CODE" "$DEVICE_MARKET" > screenshots/set_model_log.txt 2>&1 || echo "Model patch failed, continuing with default model"
            cat screenshots/set_model_log.txt
            adb shell "settings put global device_name '$DEVICE_MARKET'" || echo "device_name failed"

            adb shell settings put secure immersive_mode_confirmations confirmed
            adb shell settings put global policy_control immersive.full=*
            adb shell settings put global policy_control null
            adb shell settings put secure show_ime_with_hard_keyboard 0
            adb shell wm size ${SCREEN_W}x${SCREEN_H}
            adb shell wm density ${SCREEN_DPI}
            sleep 10

            adb shell input keyevent KEYCODE_WAKEUP
            adb shell input keyevent 82
            adb shell input keyevent KEYCODE_HOME
            sleep 8
            adb exec-out screencap -p > screenshots/01_home.png

            adb shell am start -a android.settings.SETTINGS
            sleep 8
            adb exec-out screencap -p > screenshots/02_settings.png

            adb shell am start -a android.settings.DEVICE_INFO_SETTINGS
            sleep 8
            adb exec-out screencap -p > screenshots/03_about_phone_top.png

            adb shell input swipe ${SWIPE_X} ${SWIPE_Y1} ${SWIPE_X} ${SWIPE_Y2} 400
            sleep 3
            adb exec-out screencap -p > screenshots/04_about_phone_scrolled.png

            adb shell input swipe ${SWIPE_X} ${SWIPE_Y1} ${SWIPE_X} ${SWIPE_Y2} 400
            sleep 3
            adb exec-out screencap -p > screenshots/05_about_phone_scrolled_more.png

            adb shell am start -a android.settings.DISPLAY_SETTINGS
            sleep 6
            adb exec-out screencap -p > screenshots/06_display_settings.png

            bash scripts/chrome-deviceinfo.sh > screenshots/chrome_log.txt 2>&1 || echo "Chrome step failed, see chrome_log.txt"
            cat screenshots/chrome_log.txt

            adb shell wm size > screenshots/display_info.txt
            adb shell wm density >> screenshots/display_info.txt
            adb shell getprop > screenshots/all_props.txt
            adb shell getprop ro.product.model > screenshots/model.txt
            adb shell getprop ro.product.brand >> screenshots/model.txt
            adb shell getprop ro.product.manufacturer >> screenshots/model.txt
            adb shell getprop ro.build.display.id >> screenshots/model.txt
            adb shell getprop ro.build.version.release >> screenshots/model.txt

            ls -l screenshots

            # Install last, so a failed install still leaves all other results
            bash scripts/bluesky/install-apk.sh > screenshots/install_log.txt 2>&1; rc=$?; cat screenshots/install_log.txt; exit $rc

      - name: Upload Screenshots
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: emulator-screenshots
          path: screenshots/
          if-no-files-found: warn
          retention-days: 7
