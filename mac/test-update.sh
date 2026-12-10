#!/bin/zsh
# End-to-end check of auto-update, run on this Mac with no clicks:
#   1. builds the app as it is now, Developer ID signed (not notarized), as the "old" copy
#   2. builds the same code as version 9.9.9 in a signed .dmg, signs it with the EdDSA key
#      in the login keychain, and serves it with a feed from a local web server
#   3. points the old copy at that feed, has Sparkle check, download and verify it,
#      quits the old copy, and checks that the app on disk is now 9.9.9 and still signed
# The installed app is quit during the test and opened again at the end. Nothing is
# published and Info.plist is put back.
#   ./test-update.sh
set -uo pipefail
cd "$(dirname "$0")"
fail=0
pass() { echo "PASS | $1"; }
bad() { echo "FAIL | $1"; fail=1; }

WORK=$(mktemp -d /tmp/ym-update.XXXXXX)
PORT=8765
pkill -f "http.server $PORT" 2> /dev/null   # a server left over from an interrupted run
DOMAIN=com.jjrefling.youremuted
INSTALLED="$HOME/Applications/You're Muted.app"
cp Resources/Info.plist "$WORK/Info.plist.orig"
was_running=0
pgrep -x YoureMuted > /dev/null && was_running=1

cleanup() {
  cp "$WORK/Info.plist.orig" Resources/Info.plist
  [[ -n "${SERVER:-}" ]] && kill "$SERVER" 2> /dev/null
  pkill -f "$WORK/old/You're Muted.app" 2> /dev/null
  defaults delete $DOMAIN SUFeedURL 2> /dev/null
  defaults delete $DOMAIN SUAutomaticallyUpdate 2> /dev/null
  defaults delete $DOMAIN SULastCheckTime 2> /dev/null
  (( was_running )) && [[ -d "$INSTALLED" ]] && open "$INSTALLED"
}
trap cleanup EXIT INT TERM

echo "== 1. The old copy (this code, signed)"
./build.sh --signed --no-notarize > "$WORK/build-old.txt" 2>&1 || { tail -20 "$WORK/build-old.txt"; bad "old build"; exit 1; }
OLD_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
mkdir -p "$WORK/old"
ditto "build/You're Muted.app" "$WORK/old/You're Muted.app"
APP="$WORK/old/You're Muted.app"
pass "old copy built: $OLD_VERSION"

echo "== 2. The update (the same code as 9.9.9)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 9.9.9" -c "Set :CFBundleVersion 999" Resources/Info.plist
./build.sh --signed --no-notarize > "$WORK/build-new.txt" 2>&1 || { tail -20 "$WORK/build-new.txt"; bad "update build"; exit 1; }
cp "$WORK/Info.plist.orig" Resources/Info.plist
mkdir -p "$WORK/feed"
cp build/YoureMuted-9.9.9.dmg "$WORK/feed/"
SIGN=$(ls .build*/artifacts/sparkle/Sparkle/bin/sign_update | head -1)
ATTRS=$("$SIGN" --account youre-muted "$WORK/feed/YoureMuted-9.9.9.dmg") || { bad "EdDSA signature"; exit 1; }
pass "update built and signed ($ATTRS)"
cat > "$WORK/feed/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>test feed</title>
    <item>
      <title>Version 9.9.9</title>
      <sparkle:version>999</sparkle:version>
      <sparkle:shortVersionString>9.9.9</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <enclosure url="http://127.0.0.1:$PORT/YoureMuted-9.9.9.dmg" type="application/octet-stream" $ATTRS/>
    </item>
  </channel>
</rss>
XML
(cd "$WORK/feed" && exec /usr/bin/python3 -u -m http.server $PORT --bind 127.0.0.1 > "$WORK/server.log" 2>&1) &
SERVER=$!
sleep 1
kill -0 $SERVER 2> /dev/null && grep -q "Serving HTTP" "$WORK/server.log" || { cat "$WORK/server.log"; bad "local web server on port $PORT"; exit 1; }

echo "== 3. Update the old copy"
pkill -x YoureMuted   # the installed copy (older builds have no --quit)
sleep 2
defaults write $DOMAIN SUFeedURL "http://127.0.0.1:$PORT/appcast.xml"
defaults write $DOMAIN SUAutomaticallyUpdate -bool true
defaults delete $DOMAIN SULastCheckTime 2> /dev/null
open -n "$APP" --args --updates-only
sleep 4
"$APP/Contents/MacOS/YoureMuted" --check-updates
for _ in {1..30}; do grep -q "GET /YoureMuted-9.9.9.dmg" "$WORK/server.log" && break; sleep 1; done
grep -q "GET /appcast.xml" "$WORK/server.log" && pass "the app read the feed" || bad "the app never read the feed"
grep -q "GET /YoureMuted-9.9.9.dmg" "$WORK/server.log" && pass "the app downloaded the update" || bad "the app never downloaded the update"
sleep 8   # Sparkle checks the EdDSA and code signatures and unpacks the .dmg
"$APP/Contents/MacOS/YoureMuted" --quit
for _ in {1..45}; do
  v=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2> /dev/null)
  [[ "$v" == "9.9.9" ]] && break
  sleep 1
done
[[ "$v" == "9.9.9" ]] && pass "the app on disk is now 9.9.9 (was $OLD_VERSION)" || bad "the app on disk is still $v"
codesign --verify --deep --strict "$APP" 2> /dev/null && pass "the updated app's signature verifies" || bad "the updated app's signature"
codesign -dv "$APP" 2>&1 | grep -q "TeamIdentifier=RB78BTAW9A" && pass "the updated app is signed by the same team" || bad "team ID"

echo
(( fail == 0 )) && echo "UPDATE TEST PASSED" || { echo "UPDATE TEST FAILED (log: ~/Library/Logs/YoureMuted.log, $WORK)"; trap - EXIT; cleanup; }
exit $fail
