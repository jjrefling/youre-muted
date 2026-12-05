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

step "Logic (the overlay rule and the Zoom, Teams and Meet readers)"
"$BIN" --self-test | grep -E "FAIL|passed" || fail=1
"$BIN" --self-test > /dev/null || fail=1

step "Drawing (three levels rendered to images)"
OUT=$(mktemp -d)
"$BIN" --render "$OUT" > /dev/null
for n in 1 2 3; do
  size=$(stat -f%z "$OUT/level$n.png" 2>/dev/null || echo 0)
  if (( size > 5000 )); then echo "PASS | level$n.png rendered ($size bytes)"; else echo "FAIL | level$n.png missing or empty"; fail=1; fi
done
echo "Images are in $OUT"

step "The running app (real windows during a preview)"
"$BIN" --integration-test || fail=1

step "The signed bundle"
codesign --verify --deep --strict "$APP" 2>&1 && echo "PASS | code signature verifies" || { echo "FAIL | code signature"; fail=1; }
plutil -lint "$APP/Contents/Info.plist" > /dev/null && echo "PASS | Info.plist is valid" || { echo "FAIL | Info.plist"; fail=1; }
[[ -f "$APP/Contents/Resources/AppIcon.icns" ]] && echo "PASS | app icon is in the bundle" || { echo "FAIL | app icon missing"; fail=1; }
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
