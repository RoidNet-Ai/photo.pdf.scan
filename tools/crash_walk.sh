#!/usr/bin/env bash
# Fresh-install cold-launch + walk check of a RELEASE apk on the emulator.
# Usage: crash_repro.sh <apk> <outdir>
set -uo pipefail
APK="$1"; OUT="${2:-crash-out}"
PKG=com.roidnet.photo.pdf.scan
ACT=com.roidnet.photo_pdf_scan.MainActivity
mkdir -p "$OUT"
echo "== device =="; adb shell getprop ro.product.cpu.abi; adb shell getprop ro.build.version.sdk
adb uninstall "$PKG" >/dev/null 2>&1 || true
echo "== install $APK =="
adb install -r "$APK" 2>&1 | tee "$OUT/install.txt"
adb shell dumpsys package "$PKG" | grep -E 'versionCode|versionName|primaryCpuAbi|firstInstallTime' | head -5 || true
adb logcat -c || true
echo "== cold launch =="
adb shell am start -S -W -n "$PKG/$ACT" 2>&1 | tee "$OUT/launch.txt" || true
sleep 15
PID=$(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r' || true)
echo "PID after cold launch: ${PID:-DEAD}"
for i in 1 2; do adb exec-out screencap -p > "$OUT/01_cold_launch_home.png" 2>/dev/null; [ -s "$OUT/01_cold_launch_home.png" ] && break; sleep 2; done
[ -s "$OUT/01_cold_launch_home.png" ] || { echo "::error::screencap wrote nothing for 01_cold_launch_home.png after two attempts"; exit 1; }

dump_ui() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml "$OUT/ui.xml" >/dev/null 2>&1 || true
}
dismiss_anr() {
  # Pixel Launcher ANR dialog intermittently blocks the whole walk on
  # GitHub emulators; close it whenever it appears.
  dump_ui
  if grep -q "isn't responding" "$OUT/ui.xml" 2>/dev/null; then
    echo "ANR dialog found, closing"
    python3 - "$OUT/ui.xml" > /tmp/anr.txt <<'PYEOF3'
import re,sys
xml=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
for m in re.finditer(r'<node[^>]*>',xml):
    tag=m.group(0)
    labels=re.findall(r'(?:text|content-desc)="([^"]*)"',tag)
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',tag)
    if b and any(l in ("Close app","Wait") for l in labels):
        print((int(b.group(1))+int(b.group(3)))//2,(int(b.group(2))+int(b.group(4)))//2); break
PYEOF3
    local ax ay; read -r ax ay < /tmp/anr.txt || true
    if [ -n "${ax:-}" ]; then adb shell input tap "$ax" "$ay"; sleep 3; fi
    adb shell am start -n "$PKG/$ACT" >/dev/null 2>&1 || true; sleep 4
  fi
}
tap_text() {
  local needle="$1"
  dismiss_anr
  dump_ui
  python3 - "$needle" "$OUT/ui.xml" > /tmp/tap.txt <<'PYEOF'
import re,sys
needle,path=sys.argv[1],sys.argv[2]
try: xml=open(path,encoding='utf-8',errors='ignore').read()
except OSError: sys.exit(0)
for m in re.finditer(r'<node[^>]*>',xml):
    tag=m.group(0)
    labels=re.findall(r'(?:text|content-desc)="([^"]*)"',tag)
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',tag)
    if b and any(needle.lower() in l.lower() for l in labels if l):
        print((int(b.group(1))+int(b.group(3)))//2,(int(b.group(2))+int(b.group(4)))//2); break
PYEOF
  local x y; read -r x y < /tmp/tap.txt || true
  if [ -z "${x:-}" ]; then echo "tap not found: $needle"; return 1; fi
  echo "tap $needle at $x $y"; adb shell input tap "$x" "$y"; sleep 3
}
tap_retry() {
  local needle="$1" i
  for i in 1 2 3 4 5 6; do
    if tap_text "$needle"; then return 0; fi
    echo "retry $i for $needle"; sleep 5
  done
  return 1
}
shot() { local f="$OUT/$1.png"; for i in 1 2; do adb exec-out screencap -p > "$f" 2>/dev/null; [ -s "$f" ] && break; sleep 2; done; [ -s "$f" ] || { echo "::error::screencap wrote nothing for $1 after two attempts; this lane's evidence would be missing that frame"; exit 1; }; echo "captured $1"; }
back() { adb shell input keyevent KEYCODE_BACK || true; sleep 2; }

if [ -n "$PID" ]; then
  # Free path: pick -> guides -> free guide -> sample -> order -> cap ->
  # preview -> export screen. No paywall may interrupt this path.
  tap_text "Start a PDF" || true; shot 02_pick
  tap_text "Paperwork guides" || true; shot 03_guides_free_locked
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -30 || true
  tap_text "Iqama renewal" || true; shot 04_free_guide
  tap_text "Try these sample pages" || true; sleep 4; shot 05_order_free_counter
  tap_text "Next" || true; shot 06_cap
  tap_text "Create a preview" || true; sleep 6; shot 07_preview
  tap_retry "readable" || true
  tap_retry "Save or share" || true; shot 08_export
  # Settings from the export header, then back to the order screen.
  tap_retry "Settings" || true; shot 09_settings
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -40 || true
  back; back; back; back; shot 10_back_at_order
  # Clear the draft so the guides entry (empty-draft pick screen) returns.
  tap_retry "Clear this draft" || true
  tap_retry "Clear pages" || true; sleep 3; back; shot 11_home_cleared
  tap_retry "Start a PDF" || true
  tap_retry "Paperwork guides" || true; shot 12_guides_again
  tap_retry "Family visit" || true; shot 13_locked_guide_sheet
  tap_retry "Go Pro to unlock" || true; sleep 5; shot 14_paywall
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -40 || true
  # Closing the first paywall must show the discount offer; closing that
  # goes home (fleet paywall-discount rule).
  tap_retry "Continue for free" || true; sleep 4; shot 15_discount_offer
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -40 || true
  tap_retry "Continue for free" || true; sleep 3; shot 16_home_after_discount
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -40 || true
  # Rewarded entry visible on home before free exhaustion; banner above
  # the bottom bar; Latin digits only in the UI dump.
  grep -qi "Watch a video" "$OUT/ui.xml" && echo "CHECK rewarded-entry-home OK" || echo "CHECK rewarded-entry-home MISSING"
  python3 - "$OUT/ui.xml" <<'PYEOF2'
import re,sys
xml=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
bad=[c for c in xml if '\u0660'<=c<='\u0669']
print("CHECK latin-digits-home", "OK" if not bad else f"FAIL {len(bad)} arabic-indic")
PYEOF2
  # Rewarded actually opens from the home entry (preloaded), then close it.
  tap_retry "Watch a video" || true; sleep 12; shot 16b_rewarded_ad
  back; sleep 3; shot 16c_after_rewarded
  # Settings: WhatsApp button, no phone number as text.
  tap_retry "Settings" || true; shot 17_settings_whatsapp
  dump_ui; grep -oE 'text="[^"]+"' "$OUT/ui.xml" | head -40 || true
  grep -qi "WhatsApp" "$OUT/ui.xml" && echo "CHECK whatsapp-button OK" || echo "CHECK whatsapp-button MISSING"
  grep -qE "\+963|\+90|905510185488" "$OUT/ui.xml" && echo "CHECK phone-number-text FAIL" || echo "CHECK phone-number-text OK-none"
  back; shot 18_home_again
  # App-open only shows from home: go home first, then background/return.
  tap_retry "Home" || true; sleep 3; shot 18b_home_before_background
  adb shell input keyevent KEYCODE_HOME; sleep 10
  adb shell am start -n "$PKG/$ACT" >/dev/null 2>&1 || true; sleep 6; shot 19_after_resume_appopen
  back; sleep 3; shot 19b_after_appopen_close
  # Launcher icon proof.
  adb shell input keyevent KEYCODE_HOME; sleep 3; shot 20_launcher_icon
  adb shell am start -n "$PKG/$ACT" >/dev/null 2>&1 || true; sleep 4; shot 21_home_final
  PID=$(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r' || true)
  echo "PID after walk: ${PID:-DEAD}"
fi

adb logcat -d > "$OUT/logcat.txt" 2>&1 || true
echo "== fatal / flutter errors =="
grep -nE 'FATAL EXCEPTION|AndroidRuntime|Process: com.roidnet|E/flutter|Unhandled|SIGSEGV|SIGABRT' "$OUT/logcat.txt" | head -40 || true
echo "== app log tail =="
grep -iE 'photo.pdf.scan|flutter|AdsInit|billing|RevenueCat|Purchases' "$OUT/logcat.txt" | tail -60 || true
echo "== ad formats proof =="
for f in banner interstitial rewarded native app-open; do grep -q "AdsInit: $f loaded" "$OUT/logcat.txt" && echo "AD $f LOADED" || echo "AD $f not-loaded"; done
for f in interstitial rewarded app-open; do grep -q "AdsInit: $f shown" "$OUT/logcat.txt" && echo "AD $f SHOWN" || echo "AD $f not-shown"; done
grep -E "AdsInit: (interstitial|rewarded|app-open|banner|native) (load failed|show failed|skipped)" "$OUT/logcat.txt" | tail -10 || true
ls -la "$OUT"
if [ -z "${PID:-}" ]; then echo "RESULT CRASH process-dead"; exit 2; fi
if grep -q 'FATAL EXCEPTION' "$OUT/logcat.txt"; then echo "RESULT CRASH fatal-exception"; exit 3; fi
echo "RESULT ALIVE pid=$PID"
