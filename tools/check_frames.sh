#!/usr/bin/env bash
# Holds the capture to what it claims to be.
#
# A screenshot that never left the splash screen looks like evidence and is not:
# it is byte-identical to the launch frame, and a flat launch screen compresses
# far smaller than a real screen. Both are checked here, because nothing else
# looks at what the capture landed on.
set -uo pipefail

app_dir="${1:-screenshots}"
display_dir="${2:-screenshots-display}"
floor_bytes="${FRAME_FLOOR_BYTES:-40960}"

fail() { echo "::error::$1"; exit 1; }

[ -d "$app_dir" ] || fail "no $app_dir directory, so there is nothing to check"
[ -d "$display_dir" ] || fail "no $display_dir directory, so there is nothing to check"

app_frames=$(find "$app_dir" -name '*.png' | sort)
app_count=$(printf '%s' "$app_frames" | grep -c . || true)
[ "$app_count" -ge 1 ] || fail "no app frames in $app_dir"

small=0
while IFS= read -r frame; do
  [ -n "$frame" ] || continue
  size=$(stat -c%s "$frame")
  if [ "$size" -lt "$floor_bytes" ]; then
    echo "$frame is $size bytes, under the $floor_bytes floor: a flat launch screen or a blank render, not a screen"
    small=$((small + 1))
  fi
done <<< "$app_frames"
[ "$small" -eq 0 ] || fail "$small of $app_count app frames are under the floor"

display_frames=$(find "$display_dir" -name '*.png' | sort)
display_count=$(printf '%s' "$display_frames" | grep -c . || true)
[ "$display_count" -ge 2 ] || fail "only $display_count whole-display frames, so nothing can show the screen changed"

launch=$(printf '%s\n' "$display_frames" | head -1)
launch_sum=$(md5sum "$launch" | cut -d' ' -f1)
same=0
differ=0
while IFS= read -r frame; do
  [ -n "$frame" ] || continue
  if [ "$(md5sum "$frame" | cut -d' ' -f1)" = "$launch_sum" ]; then
    same=$((same + 1))
  else
    differ=$((differ + 1))
  fi
done <<< "$display_frames"
[ "$differ" -ge 1 ] || fail "all $display_count whole-display frames are byte-identical to the launch frame, so the capture never left the splash"

echo "app frames checked: $app_count, every one at or over $floor_bytes bytes"
echo "whole-display frames checked: $display_count, $differ differ from the launch frame, $same identical to it (the launch frame itself is one of them)"
