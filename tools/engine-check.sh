#!/bin/bash
# engine-check.sh — real windows, captured from the window server, without anything appearing on the screen.
# Every window it opens sits at the lowest window level, under the system desktop picture: nobody sees it, but the
# window server draws it and `screencapture -l <window>` captures it.
#
#   tools/engine-check.sh [out-dir]                        engine (wallpaper, tiles, island) + every app screen
#   CHECK_TRACK=spotify:track:<id> tools/engine-check.sh   the island shows that real catalogue track; its cover is
#                                                          fetched the app's normal way (Spotify oEmbed)
#
# Default out-dir: build/engine-check. Needs the Debug build (xcodebuild ... -derivedDataPath build/mac build) and
# Screen Recording permission for the terminal. Writes a test config into the build's own shared folder and puts
# the old one back. Prints whether the island hangs centred under the real notch.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
out=${1:-build/engine-check}; mkdir -p "$out"
app=build/mac/Build/Products/Debug/Velvane.app
engine="$app/Contents/Library/LoginItems/VelvaneEngine.app/Contents/MacOS/VelvaneEngine"
[ -x "$engine" ] || { echo "no engine build at $engine — build the Debug app first"; exit 2; }
group=$(/usr/libexec/PlistBuddy -c "Print :VelvaneAppGroup" "$app/Contents/Library/LoginItems/VelvaneEngine.app/Contents/Info.plist")
container="$HOME/Library/Group Containers/$group"
mkdir -p "$container"
had_config=0; [ -f "$container/config.json" ] && { cp "$container/config.json" "$out/config.backup.json"; had_config=1; }
had_np=0; [ -f "$container/NowPlaying/state.json" ] && had_np=1
cat > "$container/config.json" <<'JSON'
{"wallpaperEnabled": true, "wallpaper": {"kind": "bundled", "value": "vortex", "motion": true},
 "pauseWhenCovered": false, "pauseOnBattery": false, "pauseInLowPower": false,
 "island": {"enabled": true, "showWhenIdle": false, "expandOnHover": true},
 "tiles": [{"name": "Op-art", "x": 16, "y": 595, "size": 164, "pictures": ["set:opart"], "interval": 0.25, "flashColor": "black"},
           {"name": "Cosmos", "x": 196, "y": 595, "size": 164, "pictures": ["set:cosmos"], "interval": 0.25, "flashColor": "white"}],
 "onboarded": true}
JSON
if [ -n "${CHECK_TRACK:-}" ]; then
  id=${CHECK_TRACK##*:}
  title=$(curl -s -m 15 "https://open.spotify.com/oembed?url=https://open.spotify.com/track/$id" | python3 -c "import json,sys; print(json.load(sys.stdin).get('title',''))" 2>/dev/null)
  export VELVANE_CHECK_TRACK="$CHECK_TRACK" VELVANE_CHECK_TITLE="${title:-Spotify track}"
fi
capture() { # log-file pattern
  while read -r stage _ num title _rest; do
    f="$out/$stage-$title.png"
    [ -f "$f" ] && continue
    screencapture -x -o -l"$num" "$f" 2>/dev/null && shots=$((shots + 1))
    case $title in Velvane_Wallpaper) perl -e 'select(undef,undef,undef,0.4)'; screencapture -x -o -l"$num" "${f%.png}-b.png" 2>/dev/null ;; esac
  done < <(grep -E "$2" "$1")
}
shots=0
"$engine" --hidden-check > "$out/engine.log" 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null; do capture "$out/engine.log" "^(compact|expanded) window"; perl -e 'select(undef,undef,undef,0.3)'; done
"$app/Contents/MacOS/Velvane" --hidden-windows 6 > "$out/app.log" 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null; do capture "$out/app.log" "^app window"; perl -e 'select(undef,undef,undef,0.3)'; done
if [ $had_config -eq 1 ]; then cp "$out/config.backup.json" "$container/config.json"; else python3 -c "import os,sys; os.remove(sys.argv[1])" "$container/config.json"; fi
[ $had_np -eq 0 ] && [ -f "$container/NowPlaying/state.json" ] && python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$container/NowPlaying"
# does the island hang centred under the notch? (top-left coordinates, points)
python3 - "$out/engine.log" <<'PY'
import re, sys
log = open(sys.argv[1]).read()
n = re.search(r"^notch (-?\d+),(-?\d+) (\d+)x(\d+) real (\w+)", log, re.M)
w = re.search(r"^compact window \d+ Velvane_Island (\d+)x(\d+) at (-?\d+),(-?\d+)", log, re.M)
if n and w:
    nx, ny, nw, nh = map(int, n.groups()[:4]); ww, wh, wx, wy = map(int, w.groups())
    print(f"notch {nw}x{nh} at x={nx} (real notch: {n.group(5)}); island panel centre x={wx + ww / 2:.0f}, notch centre x={nx + nw / 2:.0f}, panel top y={wy}")
    print("island under the notch:", "yes" if abs((wx + ww / 2) - (nx + nw / 2)) <= 1 and wy == 0 else "NO")
PY
echo "captured $shots window(s) into $out"
