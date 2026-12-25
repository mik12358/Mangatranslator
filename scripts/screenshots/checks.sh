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
