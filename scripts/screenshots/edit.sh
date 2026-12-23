# Opens the correction of the balloon "TO FIND SOMEONE STRONGER THAN ME." on the
# last page of the last book, by its place in the 1500 x 940 window at 20, 40.
/tmp/window click 1247 480; sleep 2
/tmp/window list
screencapture -x -R20,40,1500,940 "$out/edit-window.png"
sheet=$(/tmp/window list | awk '$4 < 900 {print $1; exit}')
[ -n "$sheet" ] && screencapture -x -o -l"$sheet" "$out/edit.png"
osascript -e 'tell application "System Events" to key code 53'; sleep 1
