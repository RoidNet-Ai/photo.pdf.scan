#!/usr/bin/env bash
# Runs on the CI runner inside an Android emulator: installs the debug build,
# walks the app, and captures real screenshots from the device.
set -uo pipefail

pkg=com.roidnet.photo.pdf.scan
out=build/emulator-shots
mkdir -p "$out"

shot() { local f="$out/$1.png"; for i in 1 2; do adb exec-out screencap -p > "$f" 2>/dev/null; [ -s "$f" ] && break; sleep 2; done; [ -s "$f" ] || { echo "::error::screencap wrote nothing for $1 after two attempts; this lane's evidence would be missing that frame"; exit 1; }; echo "captured $1"; }
tap() { adb shell input tap "$1" "$2" || true; sleep "${3:-2}"; }

dump_ui() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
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
    sys.exit(4)
pat = re.compile(sys.argv[1])
clipped = False
for node in root.iter('node'):
    text = (node.get('text') or '') + ' ' + (node.get('content-desc') or '')
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds') or '')
    if not (text.strip() and pat.search(text) and m):
        continue
    x1, y1, x2, y2 = (int(m.group(1)), int(m.group(2)), int(m.group(3)), int(m.group(4)))
    # The dump's window ends at the navigation bar's top edge and an immersive
    # app paints underneath it, so a label down there comes back clipped to
    # nothing. That is not the same as absent: exit 3 says "it is there but the
    # viewport ate it", and the walk scrolls by the inset before refusing.
    if x2 - x1 < 2 or y2 - y1 < 2:
        clipped = True
        continue
    print((x1 + x2) // 2, (y1 + y2) // 2)
    sys.exit(0)
sys.exit(3 if clipped else 4)
PY
}

inset_px() {  # the navigation bar's height in px, from this device's own density
  local dpi
  dpi=$(adb shell wm density 2>/dev/null | sed -n 's/.*: *//p' | tr -dc '0-9')
  [ -z "$dpi" ] && dpi=288
  echo $(( 48 * dpi / 160 ))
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
  else
    echo "tapbox '$pattern': no node matched - the screen is not the one this step expects"
    for i in 1 2; do adb exec-out screencap -p > "/tmp/missed_${pattern// /_}.png" 2>/dev/null; [ -s "/tmp/missed_${pattern// /_}.png" ] && break; sleep 2; done
    [ -s "/tmp/missed_${pattern// /_}.png" ] || { echo "::error::screencap wrote nothing for _}.png after two attempts"; exit 1; }
    echo "dumped the screen to /tmp/missed_${pattern// /_}.png; stopping rather than tapping a guessed point"
    exit 1
  fi
  sleep "$wait"
}

tapw() {  # pattern fx% fy% [wait]  -- content-desc tap with retries, fraction fallback
  local pat="$1" fx="$2" fy="$3" wait="${4:-3}" i=0 coords W H rc=0
  while [ "$i" -lt 3 ]; do
    coords=$(find_node "$pat"); rc=$?
    if [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ]; then break; fi
    sleep 3; i=$((i+1))
  done
  read W H <<EOF2
$(adb shell wm size | sed 's/.*: //' | tr 'x' ' ')
EOF2
  if [ "$rc" -eq 3 ]; then
    ins=$(inset_px)
    echo "tapw '$pat': the label is in the dump but the viewport clipped it to nothing - scrolling $ins px (48 dp at this density) and reading again"
    adb shell input swipe $((W/2)) $((H*3/5)) $((W/2)) $((H*3/5 - ins)) 400 || true
    sleep 2
    coords=$(find_node "$pat"); rc=$?
  fi
  if [ -n "$coords" ]; then echo "tapw '$pat' at $coords"; adb shell input tap $coords || true
  else
    echo "tapw '$pat': no node matched - the screen is not the one this step expects"
    adb exec-out uiautomator dump /dev/tty 2>/dev/null | head -c 2000 || true
    for i in 1 2; do adb exec-out screencap -p > "/tmp/missed_${pat// /_}.png" 2>/dev/null; [ -s "/tmp/missed_${pat// /_}.png" ] && break; sleep 2; done
    [ -s "/tmp/missed_${pat// /_}.png" ] || { echo "::error::screencap wrote nothing for _}.png after two attempts"; exit 1; }
    echo "dumped the screen to /tmp/missed_${pat// /_}.png; stopping rather than tapping a guessed point"
    exit 1
  fi
  sleep "$wait"
}

echo "waiting for device"; adb wait-for-device
for s in window_animation_scale transition_animation_scale animator_duration_scale; do
  adb shell settings put global "$s" 0 || true
done
adb shell wm size || true
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell settings put global anr_show_background 0 || true

# The picker has nothing to pick on a fresh emulator, and the app's own seeded
# draft is a strip of thumbnails that the screen does not make tappable. So the
# walk photographs three real pages: plain A4 sheets written here, pushed into
# the device gallery, then chosen through the system picker.
seed_gallery() {
  python3 - <<'PY2'
import zlib, struct

def png(path, w, h, rows):
    raw = b''.join(b'\x00' + row for row in rows)
    def chunk(tag, data):
        c = struct.pack('>I', len(data)) + tag + data
        return c + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)
    head = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', head)
        + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b''))

W, H = 1240, 1754
def sheet(title_bar, lines, shade):
    rows = []
    for y in range(H):
        if y < 130:
            rows.append(bytes([shade[0], shade[1], shade[2]]) * W)
        elif any(abs(y - top) < 9 for top in lines):
            rows.append(bytes([70, 78, 92]) * 180 + bytes([255, 255, 255]) * (W - 180))
        else:
            rows.append(bytes([255, 255, 255]) * W)
    return rows

# Three pages of an ordinary document: a header band, a title line and text.
png('/tmp/page1.png', W, H, sheet((32, 52, 84), [200, 300, 360, 420, 480, 600, 660, 720, 780, 900, 960, 1020], (32, 52, 84)))
png('/tmp/page2.png', W, H, sheet((32, 52, 84), [200, 320, 380, 440, 560, 620, 680, 800, 860, 920, 1040, 1100], (32, 52, 84)))
png('/tmp/page3.png', W, H, sheet((32, 52, 84), [200, 300, 420, 480, 540, 660, 720, 840, 900, 960, 1080], (32, 52, 84)))
PY2
  for n in 1 2 3; do
    adb push "/tmp/page$n.png" "/sdcard/Pictures/page$n.png" >/dev/null 2>&1 || true
    adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE \
      -d "file:///sdcard/Pictures/page$n.png" >/dev/null 2>&1 || true
  done
  sleep 3
  adb shell content query --uri content://media/external/images/media \
    --projection _display_name 2>/dev/null | head -5 || true
}

seed_gallery
echo "installing"
adb install -r build/app/outputs/flutter-apk/app-debug.apk

echo "launching"
adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 || true
sleep 12

# 1. Home, with the capture build's draft already in it.
wait_node 'Start a PDF|Choose photos|Paperwork guides|Recent draft pages' 240
shot 01-home; dump_ui 01

# 2. Three pages chosen through the system picker, so the wizard, the page
#    list and the preview all carry real pages rather than an empty strip.
tapw 'Start a PDF' 50 55 8
wait_node 'Choose photos|Where are your pages' 120
tapw 'Choose photos' 50 55 8
wait_node 'Add|Done|Select|Photos|Recent' 120
# The picker's grid: tap the first three cells by their own bounds.
dump_ui picker
python3 - <<'PY2' > /tmp/cells.txt
import re, xml.etree.ElementTree as ET
try:
    root = ET.parse('/tmp/ui.xml').getroot()
except Exception:
    raise SystemExit(0)
seen = 0
for node in root.iter('node'):
    if node.get('clickable') != 'true':
        continue
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds') or '')
    if not m:
        continue
    x = (int(m.group(1)) + int(m.group(3))) // 2
    y = (int(m.group(2)) + int(m.group(4))) // 2
    if y < 400 or y > 1900:
        continue
    print(x, y)
    seen += 1
    if seen == 3:
        break
PY2
  while read -r x y; do
    [ -n "${x:-}" ] || continue
    echo "pick cell $x,$y"; adb shell input tap "$x" "$y" || true; sleep 2
  done < /tmp/cells.txt
tapw 'Add|Done|Select|أضف|تم' 50 92 6
wait_node 'Pages|Page 1|Preview|Create a preview|Order' 120
shot 02-pages; dump_ui 02
# Step 2 of 4 ends in Next; the wizard's own button says what it says, so the
# walk follows it rather than guessing the next screen's name.
tapw '^Next$|Next' 50 92 10
wait_node 'STEP 3|size|Size|Quality|preview|Preview' 60 || true
shot 03-step3; dump_ui 03
tapw '^Next$|Next|Create a preview|Preview' 50 92 10
wait_node 'STEP 4|Save|Export|Share|Done|preview' 60 || true
shot 04-step4; dump_ui 04
# Save or share stays grey until the readability box is ticked, and the box is
# a checkbox with no label of its own, so it is taken from the hierarchy.
dump_ui 04-check
python3 - <<'PY2' > /tmp/chk.txt
import re, xml.etree.ElementTree as ET
try:
    root = ET.parse('/tmp/ui.xml').getroot()
except Exception:
    raise SystemExit(0)
for node in root.iter('node'):
    if node.get('checkable') != 'true':
        continue
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds') or '')
    if not m:
        continue
    print((int(m.group(1)) + int(m.group(3))) // 2,
          (int(m.group(2)) + int(m.group(4))) // 2)
    break
PY2
coords=$(cat /tmp/chk.txt)
if [ -n "$coords" ]; then echo "readability box at $coords"; adb shell input tap $coords || true; sleep 2; fi
shot 04-checked
tapw 'Save|Export|Share|Save PDF' 50 92 10
wait_node 'Saved|Share|Export|Open|pdf' 60 || true
shot 05-export; dump_ui 05
adb shell input keyevent 4 || true; sleep 3
adb shell input keyevent 4 || true; sleep 3

# 3. The paperwork guides, which are the app's other job.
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
