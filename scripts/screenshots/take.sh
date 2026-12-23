#!/bin/bash
# Takes the app's screenshots on a GitHub macOS runner: installs the latest
# release, translates the demo volumes and photographs its windows.
# It replaces the app's settings and data, so do not run it on your own Mac.
set -uo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "Only for GitHub runners."; exit 1; }
here="$(cd "$(dirname "$0")" && pwd)"
out="$PWD/shots"; mkdir -p "$out"
id=it.mspinolo.Mangatranslator
app=/Applications/Mangatranslator.app
support="$HOME/Library/Application Support/Mangatranslator"
library="$HOME/Komga/Manga"; books="$HOME/Manga PDF"

# The virtual Mac has no Neural Engine or GPU for Vision: read text on the CPU.
python3 - <<'PY'
p = "Sources/Mangatranslator/Imaging.swift"
s = open(p).read()
a = "        request.usesLanguageCorrection = true\n"
assert a in s
s = s.replace(a, a + """        for (stage, devices) in try request.supportedComputeStageDevices {
            for device in devices { if case .cpu = device { request.setComputeDevice(device, for: stage) } }
        }
""", 1)
open(p, "w").write(s)
PY
VERSION="$(tr -d 'v[:space:]' < RELEASE)" ./scripts/build-app.sh > "$out/build.log" 2>&1 || { tail -30 "$out/build.log"; exit 1; }
cp -R build/Mangatranslator.app /Applications/
swiftc -o /tmp/window "$here/window.swift"
swiftc -o /tmp/probe "$here/probe.swift" && /tmp/probe "$here/Kenji Vol 01.pdf" > "$out/probe.txt" 2>&1
/tmp/window resize > "$out/modes.txt"; sleep 3
mkdir -p "$support" "$library" "$books"; cp "$here"/*.pdf "$books/"
python3 - "$support" "$books" <<'PY'
import glob, json, sys
support, books = sys.argv[1:]
json.dump({"version": 1, "books": [{"path": p, "scope": {"type": "all"}, "state": "idle"}
           for p in sorted(glob.glob(books + "/*.pdf"))]}, open(support + "/list.json", "w"))
term = lambda t, k, keep, o, n, e: dict(term=t, kind=k, keep=keep, origin=o, count=n, example=e)
json.dump({"version": 1, "terms": [
    term("KENJI", "name", True, "user", 9, "WHERE ARE YOU GOING, KENJI?"),
    term("-san", "honorific", True, "rule", 6, "KENJI-SAN, WAIT FOR ME!"),
    term("HUF", "sound", True, "rule", 3, "HUF..."),
    term("ROAD", "other", False, "model", 3, "THE ROAD IS STILL LONG."),
    term("SWORD", "other", False, "model", 3, "DRAW YOUR SWORD!"),
    term("MOON", "other", False, "model", 3, "THE MOON IS BRIGHT TONIGHT.")]}, open(support + "/keep.json", "w"))
PY
defaults write $id outputFolder "$library"
defaults write $id checkForUpdates -bool false
defaults write $id ApplePersistenceIgnoreState -bool true
defaults write -g AppleInterfaceStyle Dark
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
python3 "$here/demo-ollama.py" > "$out/ollama.log" 2>&1 &
sleep 2

keys() { osascript -e 'tell application "Mangatranslator" to activate' -e "delay 0.5" -e "tell application \"System Events\" to $1"; }
place() { osascript -e "tell application \"System Events\" to tell process \"Mangatranslator\"
  set position of front window to {$1, $2}
  set size of front window to {$3, $4}
end tell"; sleep 1; }
shot() { # the frontmost window
  local w; w=$(/tmp/window list | head -1); echo "$1: $w"
  screencapture -x -o -l"${w%% *}" "$out/$1.png" || screencapture -x "$out/$1.png"
}
open "$app"; sleep 6
system_profiler SPDisplaysDataType | grep -i resolution
screencapture -x "$out/screen.png"
place 20 40 1500 940
keys 'keystroke return using {command down, shift down}'
sleep 14; shot main-running
for _ in $(seq 60); do [ "$(ls "$library" 2>/dev/null | grep -c cbz)" -ge 3 ] && break; sleep 2; done
sleep 3; shot main-done; ls -la "$library"
source "$here/edit.sh"
keys 'keystroke "k" using {command down, option down}'; sleep 2; place 200 120 1000 520; shot words
/tmp/window list > "$out/windows.txt"
cp ~/Library/Logs/Mangatranslator/* "$out/" 2>/dev/null
ls -la "$out"
