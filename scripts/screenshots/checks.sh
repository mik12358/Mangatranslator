# Sourced by take.sh, last: stop and resume, the export, the popover, a small
# window. Results go to smoke.txt.
region() { screencapture -x -R"$2" "$out/$1.png"; }
main_button() { /tmp/window click 1434 66; }

osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
rm -f "$library"/Kenji*.cbz
rm -rf "$support/Work"
open "$app"; sleep 6; place 20 40 1500 940; sleep 3
main_button; sleep 9; main_button; sleep 3; shot light-stopped     # Translate, then Stop
{ echo "stopped: $(ls "$library" | grep -c Kenji) of 3 finished, kept pages: $(find "$support/Work" -name '*.jpg' | wc -l)"; } >> "$out/smoke.txt"
main_button
for _ in $(seq 60); do [ "$(ls "$library" | grep -c Kenji)" -ge 3 ] && break; sleep 2; done; sleep 3
shot light-resumed
{ echo "resumed: $(ls "$library" | grep -c Kenji) of 3 finished"; } >> "$out/smoke.txt"
/tmp/window click 110 139; sleep 2; shot light-selected            # the first book of the list
first="$library/Kenji Vol 01 [ITA].cbz"; before=$(stat -f %m "$first")
/tmp/window click 1327 219; sleep 20                               # Translate Again
{ echo "translated again: $([ "$before" != "$(stat -f %m "$first")" ] && echo yes || echo NO)"; } >> "$out/smoke.txt"
/tmp/window click 1480 961; sleep 2; region activity 20,40,1500,940
osascript -e 'tell application "System Events" to key code 53'; sleep 1
keys 'keystroke "i" using {command down, option down}'; sleep 1; shot no-options
keys 'keystroke "i" using {command down, option down}'; sleep 1
place 20 40 980 640; shot small; place 20 40 1500 940

/tmp/window click 110 875; sleep 2; place 200 120 900 560          # Tools > External LLM
/tmp/window click 295 258; sleep 2; region export-sheet 20,40,1500,940
osascript -e 'tell application "System Events" to key code 36'; sleep 15; shot external-after
{ echo "exports: $(find "$HOME/Documents" "$support" -name '*.md' 2>/dev/null | wc -l) Markdown files"; } >> "$out/smoke.txt"

# ---- Cases found in the review of December 2026 ----
note() { echo "$1" >> "$out/smoke.txt"; }
relaunch_with() {   # relaunch_with <book path>... : the list holds only these
    osascript -e 'tell application "Mangatranslator" to quit'; sleep 4
    python3 - "$support" "$@" <<'PY'
import json, sys
support, *books = sys.argv[1:]
json.dump({"version": 1, "books": [{"path": p, "scope": {"type": "all"}, "state": "idle"} for p in books]},
          open(support + "/list.json", "w"))
PY
    open "$app"; sleep 6; place 20 40 1500 940; sleep 3
}
pick_file() {       # pick_file <path> [all] : File > Import Reply, then this file (or its whole folder)
    keys 'keystroke "i" using command down'; sleep 2
    keys 'keystroke "g" using {command down, shift down}'; sleep 1
    osascript -e "tell application \"System Events\" to keystroke \"$1\""; sleep 1
    osascript -e 'tell application "System Events" to key code 36'; sleep 2
    if [ "${2:-}" = all ]; then keys 'keystroke "a" using command down'; sleep 1; fi
    osascript -e 'tell application "System Events" to key code 36'
}
exports="$HOME/Documents/Mangatranslator Exports"

# Two different books with the same name: the second must not touch the first's file.
mkdir -p "$HOME/Other"; cp "$books/Kenji Vol 02.pdf" "$HOME/Other/Kenji Vol 01.pdf"
relaunch_with "$books/Kenji Vol 01.pdf" "$HOME/Other/Kenji Vol 01.pdf" "/Volumes/Missing Disk/Kenji Vol 09.pdf"
rm -f "$library/Kenji Vol 01 [ITA].cbz"; main_button; sleep 6
note "kept awake during a run: $(pmset -g assertions | grep -c 'Mangatranslator.*Translating')"
sleep 22; shot same-name
note "same name, pages in the first book's file: $(unzip -l "$library/Kenji Vol 01 [ITA].cbz" | grep -c jpg)"
note "book on a missing disk still in the list: $(grep -c 'Missing Disk' "$support/list.json")"

# Ollama goes away in the middle: the run ends, the other book is not marked as failed.
rm -f "$library"/Kenji*.cbz; rm -rf "$support/Work"
relaunch_with "$books/Kenji Vol 01.pdf" "$books/Kenji Vol 02.pdf"
main_button; sleep 8; pkill -f demo-ollama.py; sleep 14; shot ollama-gone
note "after Ollama went away: $(python3 -c "
import json; print([b['state'] for b in json.load(open('$support/list.json'))['books']])")"
python3 "$here/demo-ollama.py" >> "$out/ollama.log" 2>&1 &
sleep 14

# Replies for two books imported together; the exported file itself is refused.
rm -rf "$support/Exports" "$exports" "$HOME/replies" "$support/Work"; mkdir -p "$HOME/replies"
relaunch_with "$books/Kenji Vol 01.pdf" "$books/Kenji Vol 02.pdf"
/tmp/window click 110 875; sleep 2; place 200 120 900 560; /tmp/window click 295 258; sleep 2
osascript -e 'tell application "System Events" to key code 36'; sleep 20
keys 'keystroke "w" using command down'; sleep 1
python3 - "$exports" "$HOME/replies" <<'PY'
import glob, os, re, sys
source, target = sys.argv[1:]
for number, path in enumerate(sorted(glob.glob(source + "/*.md")), 1):
    text = open(path, encoding="utf-8").read()
    key = re.search(r"book=([0-9a-f]+)", text).group(1)
    lines = [f"[{i}] Prova {n}" for n, i in enumerate(re.findall(r"^\[(p\d+-b\d+)\]", text, re.M), 1)]
    open(f"{target}/reply{number}.md", "w", encoding="utf-8").write(
        f"<!-- mangatranslator reply book={key} part=1/1 -->\n\n## Translation\n\n" + "\n".join(lines) + "\n")
PY
note "replies written: $(ls "$HOME/replies" | wc -l | tr -d ' ')"
rm -f "$library"/Kenji*.cbz
cp "$exports"/*01*.md "$HOME/request.md"
pick_file "$HOME/request.md"; sleep 8; shot request-refused
note "after importing the request itself: $(ls "$library" | grep -c Kenji) books written (0 expected)"
pick_file "$HOME/replies/reply1.md" all; sleep 25; shot two-replies
note "after importing two replies together: $(ls "$library" | grep -c Kenji) books written (2 expected)"
