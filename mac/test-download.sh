#!/bin/zsh
# Checks a signed .dmg the way a stranger gets it: a fresh folder, a quarantine flag like a
# browser download, then Gatekeeper's own verdict on the .dmg and on the app dragged out of it.
#   mac/test-download.sh dist/YoureMuted-0.2.0.dmg
# What a script can't check (the first-launch prompts and live calls) is in TESTING.md.
set -uo pipefail
SRC="${1:?usage: test-download.sh <path to .dmg>}"
[[ -f "$SRC" ]] || { echo "FAIL | no file at $SRC"; exit 1; }
fail=0
pass() { echo "PASS | $1"; }
bad()  { echo "FAIL | $1"; fail=1; }
quarantine() { xattr -w com.apple.quarantine "0083;$(printf %x $(date +%s));Safari;$(uuidgen)" "$1"; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/youre-muted-download.XXXXXX")
DMG="$WORK/$(basename "$SRC")"
cp "$SRC" "$DMG"
quarantine "$DMG"
echo "Testing a quarantined copy in $WORK"

echo; echo "== The .dmg"
xattr -p com.apple.quarantine "$DMG" > /dev/null 2>&1 && pass "carries a quarantine flag, like a download" || bad "quarantine flag not set"
xcrun stapler validate "$DMG" > /dev/null 2>&1 && pass "stapler validate: ticket is stapled" || bad "stapler validate"
out=$(spctl -a -t open --context context:primary-signature -vv "$DMG" 2>&1)
[[ "$out" == *"accepted"* && "$out" == *"Notarized Developer ID"* ]] && pass "spctl: accepted, Notarized Developer ID" || { bad "spctl on the .dmg"; echo "$out"; }

MNT="$WORK/mnt"
mkdir -p "$MNT"
if ! hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DMG" > /dev/null 2>&1; then
  bad "the .dmg does not open"; echo; echo "SOME CHECKS FAILED"; exit 1
fi
[[ -L "$MNT/Applications" && "$(readlink "$MNT/Applications")" == "/Applications" ]] && pass "has the Applications shortcut to drag onto" || bad "Applications shortcut missing"
[[ -d "$MNT/You're Muted.app" ]] && pass "has You're Muted.app" || bad "app missing from the .dmg"

echo; echo "== The app, dragged out (to a fresh folder, not /Applications)"
mkdir -p "$WORK/Applications"
ditto "$MNT/You're Muted.app" "$WORK/Applications/You're Muted.app"
hdiutil detach "$MNT" > /dev/null 2>&1
APP="$WORK/Applications/You're Muted.app"
quarantine "$APP"
out=$(spctl -a -t exec -vv "$APP" 2>&1)
app_ok=0
[[ "$out" == *"accepted"* && "$out" == *"Notarized Developer ID"* ]] && { pass "spctl: accepted, Notarized Developer ID"; app_ok=1; } || { bad "spctl on the app"; echo "$out"; }
xcrun stapler validate "$APP" > /dev/null 2>&1 && pass "app has its own stapled ticket (opens offline)" || bad "app ticket not stapled"
codesign --verify --deep --strict "$APP" 2>/dev/null && pass "code signature verifies" || bad "code signature"
info=$(codesign -dvv "$APP" 2>&1)
[[ "$info" == *"runtime"* ]] && pass "hardened runtime is on" || bad "hardened runtime is off"
[[ "$info" == *"Timestamp="* ]] && pass "secure timestamp" || bad "no secure timestamp"
team=$(print -r -- "$info" | sed -n 's/^TeamIdentifier=//p')
[[ -n "$team" && "$team" != "not set" ]] && pass "signed by team $team" || bad "no team identifier"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "com.apple.security.automation.apple-events" && pass "Apple Events entitlement (reads Chrome tab titles)" || bad "Apple Events entitlement missing"
archs=$(lipo -archs "$APP/Contents/MacOS/YoureMuted")
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] && pass "universal: $archs" || bad "not universal: $archs"
/usr/libexec/PlistBuddy -c "Print :NSAppleEventsUsageDescription" "$APP/Contents/Info.plist" > /dev/null 2>&1 && pass "Info.plist explains the Automation prompt" || bad "NSAppleEventsUsageDescription missing"
if command -v syspolicy_check > /dev/null; then
  syspolicy_check distribution "$APP" > "$WORK/syspolicy.txt" 2>&1 && pass "syspolicy_check distribution" || { bad "syspolicy_check distribution"; cat "$WORK/syspolicy.txt"; }
fi
# Run the downloaded copy only once Gatekeeper accepts it. A quarantined app that isn't notarized
# makes macOS show a "Not Opened" dialog on screen and the run hangs until someone clicks Done.
if (( app_ok )); then
  "$APP/Contents/MacOS/YoureMuted" --self-test > "$WORK/self-test.txt" 2>&1 && pass "logic checks from the downloaded copy: $(tail -1 "$WORK/self-test.txt")" || bad "logic checks from the downloaded copy"
else
  bad "logic checks from the downloaded copy: skipped, Gatekeeper would block it"
fi

echo
(( fail == 0 )) && echo "ALL DOWNLOAD CHECKS PASSED" || echo "SOME CHECKS FAILED"
echo "The downloaded copy stays in $WORK for the first-launch test (TESTING.md)."
exit $fail
