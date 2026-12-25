# Opens the correction of the balloon "TO FIND SOMEONE STRONGER THAN ME." on the
# last page of the last book, by its place in the 1500 x 940 window at 20, 40.
/tmp/window click 878 442; sleep 2
/tmp/window list
screencapture -x -R20,40,1500,940 "$out/edit-window.png"
sheet=$(/tmp/window list | awk '$4 < 900 {print $1; exit}')
[ -n "$sheet" ] && screencapture -x -o -l"$sheet" "$out/edit.png"
osascript -e 'tell application "System Events" to key code 53'; sleep 1

# Smoke test: save a correction, then check that the CBZ was rewritten.
book="$library/Kenji Vol 03 [ITA].cbz"
before=$(md5 -q "$book")
/tmp/window click 878 442; sleep 2
osascript -e 'tell application "System Events" to keystroke "a" using command down' \
  -e 'tell application "System Events" to keystroke "Per trovare un vero rivale."'
sleep 1; /tmp/window click 966 619; sleep 6
{ echo "correction rewrote the CBZ: $([ "$before" != "$(md5 -q "$book")" ] && echo yes || echo NO)"
  unzip -tq "$book"; } >> "$out/smoke.txt" 2>&1
shot corrected
/tmp/window click 495 132; sleep 2   # Save for Later, above the pages
