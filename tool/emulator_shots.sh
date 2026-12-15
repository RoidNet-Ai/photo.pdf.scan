#!/usr/bin/env bash
# Runs on the CI runner inside an Android emulator: installs the debug build,
# walks the app, and captures real screenshots from the device.
set -uo pipefail

pkg=com.roidnet.photo.pdf.scan
out=build/emulator-shots
mkdir -p "$out"

shot() { adb exec-out screencap -p > "$out/$1.png" || true; echo "captured $1"; }
tap() { adb shell input tap "$1" "$2" || true; sleep "${3:-2}"; }

dump_ui() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml "$out/ui-$1.xml" >/dev/null 2>&1 || true
  cp /tmp/ui.xml "$out/ui-$1.xml" 2>/dev/null || true
}

find_node() {
  local pattern="$1"
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
  python3 - "$pattern" <<'PY'
import re, sys, xml.etree.ElementTree as ET
try:
    root = ET.parse('/tmp/ui.xml').getroot()
except Exception:
    sys.exit(0)
pat = re.compile(sys.argv[1])
for node in root.iter('node'):
    text = (node.get('text') or '') + ' ' + (node.get('content-desc') or '')
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds') or '')
    if not (text.strip() and pat.search(text) and m):
        continue
    x = (int(m.group(1)) + int(m.group(3))) // 2
    y = (int(m.group(2)) + int(m.group(4))) // 2
    print(x, y)
    break
PY
}

wait_node() {
  local pattern="$1" limit="${2:-150}" t=0 coords
  while [ "$t" -lt "$limit" ]; do
    coords=$(find_node "$pattern")
    if [ -n "$coords" ]; then echo "'$pattern' on screen after ${t}s"; return 0; fi
    sleep 3; t=$((t + 3))
  done
  echo "'$pattern' never appeared"; return 1
}

tap_text() {
  local pattern="$1" fx="$2" fy="$3" wait="${4:-3}" coords
  coords=$(find_node "$pattern")
  if [ -n "$coords" ]; then echo "tap '$pattern' at $coords"; adb shell input tap $coords || true
  else echo "no node for '$pattern', tapping $fx,$fy"; adb shell input tap "$fx" "$fy" || true; fi
  sleep "$wait"
}

tapw() {  # pattern fx% fy% [wait]  -- content-desc tap with retries, fraction fallback
  local pat="$1" fx="$2" fy="$3" wait="${4:-3}" i=0 coords W H
  while [ "$i" -lt 3 ]; do
    coords=$(find_node "$pat"); [ -n "$coords" ] && break
    sleep 3; i=$((i+1))
  done
  read W H <<EOF2
$(adb shell wm size | sed 's/.*: //' | tr 'x' ' ')
EOF2
  if [ -n "$coords" ]; then echo "tapw '$pat' at $coords"; adb shell input tap $coords || true
  else echo "tapw '$pat' missed; tapping $((W*fx/100)),$((H*fy/100))"; adb shell input tap $((W*fx/100)) $((H*fy/100)) || true; fi
  sleep "$wait"
}

echo "waiting for device"; adb wait-for-device
for s in window_animation_scale transition_animation_scale animator_duration_scale; do
  adb shell settings put global "$s" 0 || true
done
adb shell wm size || true
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell settings put global anr_show_background 0 || true

echo "installing"
adb install -r build/app/outputs/flutter-apk/app-debug.apk

echo "launching"
adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 || true
sleep 12

# 1. Home, with the capture build's draft already in it.
wait_node 'Start a PDF|Choose photos|Paperwork guides|Recent draft pages' 240
shot 01-home; dump_ui 01

# 2. Open the draft that is already there. The empty first step of the wizard
#    is not a store frame: it says "Where are your pages?" over three buttons,
#    which is exactly the empty state a frame must not show.
tapw 'Recent draft pages|Page 1|Pages' 50 78 8
shot 02-draft; dump_ui 02
tapw 'Create a preview|Preview|preview' 50 92 12
shot 03-preview; dump_ui 03
tapw 'Save or share|Export|Share|Save' 50 92 12
shot 04-export; dump_ui 04
adb shell input keyevent 4 || true; sleep 3
adb shell input keyevent 4 || true; sleep 3

# 3. The paperwork guides, which are the app's other job.
tapw 'Start a PDF' 50 55 8
shot 05-step1; dump_ui 05
tapw 'Paperwork guides' 50 66 8
shot 06-guides; dump_ui 06
tapw 'Iqama|renewal|Saudi|guide|Guide' 50 30 8
shot 07-guide; dump_ui 07
adb shell input swipe 540 1800 540 700 400 || true; sleep 3
shot 08-guide-scrolled; dump_ui 08

# 4. Settings and privacy.
adb shell input keyevent 4 || true; sleep 3
tapw 'Settings' 92 6 6
shot 10-settings; dump_ui 10
tapw 'App privacy|Privacy' 50 38 6
shot 11-privacy; dump_ui 11

ls -la "$out"
