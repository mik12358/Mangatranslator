#!/bin/bash
# Takes the app's screenshots on a GitHub macOS runner: builds the app, translates the demo volumes and photographs its windows.
# It replaces the app's settings and data, so do not run it on your own Mac.
set -uo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "Only for GitHub runners."; exit 1; }
here="$(cd "$(dirname "$0")" && pwd)"
out="$PWD/shots"; mkdir -p "$out"
id=it.mspinolo.Mangatranslator
app=/Applications/Mangatranslator.app
support="$HOME/Library/Application Support/Mangatranslator"
library="$HOME/Komga/Manga"; books="$HOME/Manga PDF"

# Vision's accurate text recognition does not run on the virtual Mac, so this
# build (never published) uses the fast one.
python3 - <<'PY'
p = "Sources/Mangatranslator/Imaging.swift"
s = open(p).read()
for a, b in [("let request = VNRecognizeTextRequest()\n        request.recognitionLevel = .accurate\n        if !languages",
              "let request = VNRecognizeTextRequest()\n        request.recognitionLevel = .fast\n        if !languages"),
             ("minimumTextHeight = 0.006", "minimumTextHeight = 0.013"),
             ("topCandidates(1).first else", "topCandidates(1).first, candidate.string.count > 1 else")]:
    assert a in s, a
    s = s.replace(a, b, 1)
open(p, "w").write(s)
PY
VERSION="$(tr -d 'v[:space:]' < RELEASE)" ./scripts/build-app.sh > "$out/build.log" 2>&1 || { tail -30 "$out/build.log"; exit 1; }
cp -R build/Mangatranslator.app /Applications/
swiftc -o /tmp/window "$here/window.swift"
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
# Ollama is off: the main button offers to start it. The app notices within
# ten seconds when it is started elsewhere, here by the stand-in.
sleep 4; shot ollama-off
python3 "$here/demo-ollama.py" > "$out/ollama.log" 2>&1 &
sleep 14; shot ready
/tmp/window click 1400 66   # the main button, now "Translate 3 Books"
sleep 14; shot main-running
for _ in $(seq 60); do [ "$(ls "$library" 2>/dev/null | grep -c cbz)" -ge 3 ] && break; sleep 2; done
sleep 3; shot main-done; ls -la "$library"
source "$here/edit.sh"
/tmp/window click 110 903; sleep 2; place 200 120 860 400; shot words   # Tools > Words to Keep
keys 'keystroke "w" using command down'; sleep 1

# Smoke test: quit, reopen (the list must come back), and translate a book
# whose pages are rotated.
osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
cat "$support/list.json" > "$out/list-after-quit.json"; ls -R "$support" > "$out/support.txt"
cp "$here/test-rotated/Rotated.pdf" "$books/"
python3 - "$support/list.json" "$books/Rotated.pdf" <<'PY'
import json, sys
path, pdf = sys.argv[1:]
saved = json.load(open(path))
saved["books"].append({"path": pdf, "scope": {"type": "all"}, "state": "idle"})
json.dump(saved, open(path, "w"))
PY
open "$app"; sleep 6; place 20 40 1500 940
keys 'keystroke return using {command down, shift down}'
for _ in $(seq 30); do [ -f "$library/Rotated [ITA].cbz" ] && break; sleep 2; done; sleep 2
shot rotated
unzip -oq "$library/Rotated [ITA].cbz" -d "$out/rotated" && cat "$out/rotated/ComicInfo.xml"

# Smoke test: a reply for a sample exported in Italian, imported with French
# chosen and the book no longer in the list. It must become an Italian sample
# in the samples folder, never a book in the library.
osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
swiftc -o /tmp/seed Sources/MangaCore/*.swift "$here/seed/main.swift" \
  && /tmp/seed "$books/Kenji Vol 02.pdf" "$support" "$HOME/reply.md"
echo '{"version": 1, "books": []}' > "$support/list.json"
defaults write $id samplesFolder "$HOME/Samples"
defaults write $id targetLanguage fr
open "$app"; sleep 6; place 20 40 1500 940; sleep 2; shot welcome
keys 'keystroke "i" using command down'; sleep 2
keys 'keystroke "g" using {command down, shift down}'; sleep 1
osascript -e "tell application \"System Events\" to keystroke \"$HOME/reply.md\""; sleep 1
osascript -e 'tell application "System Events" to key code 36'; sleep 2
osascript -e 'tell application "System Events" to key code 36'; sleep 12
shot reply; screencapture -x "$out/reply-screen.png"
{ echo "samples: $(ls "$HOME/Samples" 2>&1)"; } >> "$out/smoke.txt"
/tmp/window click 110 875; sleep 2; shot external   # Tools > External LLM
keys 'keystroke "w" using command down'; sleep 1
/tmp/window click 110 931; sleep 2; place 200 120 820 420; shot saved
/tmp/window click 975 207; sleep 3   # Open, on its only row
keys 'keystroke "w" using command down'; sleep 1; shot saved-open
/tmp/window click 110 959; sleep 3; shot compare
keys 'keystroke "w" using command down'; sleep 1
keys 'keystroke "," using command down'; sleep 2; shot settings
keys 'keystroke "w" using command down'; sleep 1
defaults write $id targetLanguage it
# Light appearance, a model that is not installed, a selected book.
osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
echo '{"version": 1, "books": []}' > "$support/list.json"
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'
open "$app"; sleep 6; place 20 40 1500 940; sleep 3; shot light-welcome
osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
python3 - "$support" "$books" <<'PY'
import glob, json, sys
support, books = sys.argv[1:]
json.dump({"version": 1, "books": [{"path": p, "scope": {"type": "all"}, "state": "idle"}
           for p in sorted(glob.glob(books + "/Kenji*.pdf"))]}, open(support + "/list.json", "w"))
PY
defaults write $id model other:1b
open "$app"; sleep 6; place 20 40 1500 940; sleep 3
/tmp/window click 110 196; sleep 3; shot light-download
defaults delete $id model
source "$here/checks.sh"
{ echo "books: $(ls "$library")"; for f in "$library"/*.cbz; do unzip -tq "$f"; done; } >> "$out/smoke.txt" 2>&1
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i manga >> "$out/smoke.txt"
/tmp/window list > "$out/windows.txt"
cp ~/Library/Logs/Mangatranslator/* "$out/" 2>/dev/null
ls -la "$out"
