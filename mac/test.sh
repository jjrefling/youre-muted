#!/bin/zsh
# Runs every check that needs no call: build, logic, drawing, the running app's
# real windows, and the signed bundle. Live call checks are listed in TESTING.md.
#   ./test.sh                  everything below
#   ./test.sh --login-item     also turns "Open at Login" on and off again
set -uo pipefail
cd "$(dirname "$0")"
fail=0
step() { echo; echo "== $1"; }

step "Build and install"
./build.sh --install || { echo "FAIL | build"; exit 1; }
APP="$HOME/Applications/You're Muted.app"
BIN="$APP/Contents/MacOS/YoureMuted"
sleep 3

step "Logic (the overlay rule, the Zoom, Teams and Meet readers, and the sound check)"
"$BIN" --self-test | grep -E "FAIL|passed" || fail=1
"$BIN" --self-test > /dev/null || fail=1

step "Drawing (three levels and the amber sound flag rendered to images)"
OUT=$(mktemp -d)
"$BIN" --render "$OUT" > /dev/null
for f in level1 level2 level3 sound1 sound2 sound3; do
  size=$(stat -f%z "$OUT/$f.png" 2>/dev/null || echo 0)
  if (( size > 5000 )); then echo "PASS | $f.png rendered ($size bytes)"; else echo "FAIL | $f.png missing or empty"; fail=1; fi
done
echo "Images are in $OUT"

step "The sound reader (this Mac's output device right now)"
line=$("$BIN" --read-sound)
echo "$line"
[[ "$line" == Sound:* ]] && echo "PASS | the output device can be read" || { echo "FAIL | sound reader"; fail=1; }

step "The running app (real windows during a preview)"
"$BIN" --integration-test || fail=1

step "The signed bundle"
codesign --verify --deep --strict "$APP" 2>&1 && echo "PASS | code signature verifies" || { echo "FAIL | code signature"; fail=1; }
plutil -lint "$APP/Contents/Info.plist" > /dev/null && echo "PASS | Info.plist is valid" || { echo "FAIL | Info.plist"; fail=1; }
# The macOS the app asks for must match what the binary was built for, and stay at 13 (Ventura)
# unless that is changed on purpose: a friend on Ventura couldn't open 0.4.0, which asked for 14.
want=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist")
minos=$(vtool -show-build "$BIN" 2>/dev/null | awk '/minos/{print $2}' | sort -u | tr '\n' ' ' | sed 's/ $//')
[[ "$want" == "13.0" && "$minos" == "13.0" ]] && echo "PASS | needs macOS 13 or later (Info.plist $want, binary $minos)" || { echo "FAIL | minimum macOS: Info.plist $want, binary $minos"; fail=1; }
[[ -f "$APP/Contents/Resources/AppIcon.icns" ]] && echo "PASS | app icon is in the bundle" || { echo "FAIL | app icon missing"; fail=1; }
[[ -x "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate" ]] && echo "PASS | Sparkle is in the bundle" || { echo "FAIL | Sparkle missing"; fail=1; }
feed=$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$APP/Contents/Info.plist" 2>/dev/null)
[[ "$feed" == "https://raw.githubusercontent.com/jjrefling/youre-muted/main/mac/appcast.xml" ]] && echo "PASS | update feed is the repo's appcast.xml" || { echo "FAIL | update feed ($feed)"; fail=1; }
/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$APP/Contents/Info.plist" > /dev/null 2>&1 && echo "PASS | update signing key is in Info.plist" || { echo "FAIL | SUPublicEDKey missing"; fail=1; }
/usr/bin/python3 -c "import xml.dom.minidom,sys; xml.dom.minidom.parse('appcast.xml')" && echo "PASS | appcast.xml is valid XML" || { echo "FAIL | appcast.xml"; fail=1; }
if grep -rnE "/Users/[A-Za-z]" Sources > /dev/null; then echo "FAIL | a personal path is hard-coded in the source"; fail=1; else echo "PASS | no personal paths in the source"; fi

if [[ "${1:-}" == "--login-item" ]]; then
  step "Open at Login (turned on, then off again)"
  was=$("$BIN" --login status)
  on=$("$BIN" --login on | tail -1)
  off=$("$BIN" --login off | tail -1)
  [[ "$on" == "enabled" ]] && echo "PASS | turns on" || { echo "FAIL | did not turn on ($on)"; fail=1; }
  [[ "$off" == "not enabled" ]] && echo "PASS | turns off" || { echo "FAIL | did not turn off ($off)"; fail=1; }
  [[ "$was" == "enabled" ]] && "$BIN" --login on > /dev/null
fi

echo
(( fail == 0 )) && echo "ALL AUTOMATED CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit $fail
