#!/bin/zsh
# Builds "You're Muted.app".
#   ./build.sh                  this Mac's chip only, ad-hoc signed, for local use
#   ./build.sh --install        the same, then copies it to ~/Applications and relaunches it
#   ./build.sh --signed         the download for other people: Apple silicon + Intel, Developer ID
#                               signature, hardened runtime, notarized and stapled, in a .dmg at
#                               ../dist/YoureMuted-<version>.dmg
#   ./build.sh --signed --no-notarize   the same without Apple's notary service (a dry run)
#
# --signed needs two things in the login keychain, never in this repo:
#   a "Developer ID Application" certificate  (override with SIGN_IDENTITY="Developer ID Application: …")
#   a notarytool profile named youre-muted     (override with NOTARY_PROFILE=…)
#   Setup: xcrun notarytool store-credentials youre-muted --apple-id <email> --team-id <team>
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
APP="build/You're Muted.app"
BUNDLE_ID="com.jjrefling.youremuted"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)

compile() {  # compile <scratch dir> [extra swift build args…]
  local scratch="$1"; shift
  if ! swift build -c release --scratch-path "$scratch" "$@" > "$scratch.log.txt" 2>&1; then
    grep -E "error:" -A3 "$scratch.log.txt" | head -60
    echo "BUILD FAILED"
    exit 1
  fi
  echo "Compiled $(basename "$scratch") ($(grep -c 'warning:' "$scratch.log.txt" || true) warnings)"
}

assemble() {  # assemble <binary> <scratch dir>
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
  cp "$1" "$APP/Contents/MacOS/YoureMuted"
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  [[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  # Sparkle (auto-update). The app isn't sandboxed, so Sparkle's XPC services aren't needed.
  local framework
  framework=$(find "$2/artifacts" -path "*macos-arm64_x86_64/Sparkle.framework" -maxdepth 6 -type d | head -1)
  [[ -n "$framework" ]] || { echo "Sparkle.framework not found under $2/artifacts"; exit 1; }
  ditto "$framework" "$APP/Contents/Frameworks/Sparkle.framework"
  rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/YoureMuted"
  return 0
}

sign_sparkle() {  # sign_sparkle <identity>: inside out, before the app itself
  local fw="$APP/Contents/Frameworks/Sparkle.framework" extra=()
  [[ "$1" != "-" ]] && extra=(--timestamp)
  codesign --force --options runtime "${extra[@]}" --sign "$1" "$fw/Versions/B/Autoupdate"
  codesign --force --options runtime "${extra[@]}" --sign "$1" "$fw/Versions/B/Updater.app"
  codesign --force --options runtime "${extra[@]}" --sign "$1" "$fw"
}

notarize() {  # notarize <file>: sends it to Apple and waits for the verdict
  local out id verdict
  echo "Notarizing $(basename "$1") (usually 1 to 5 minutes)"
  out=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json) || true
  id=$(print -r -- "$out" | /usr/bin/python3 -c "import json,sys; print(json.load(sys.stdin).get('id',''))" 2>/dev/null || true)
  verdict=$(print -r -- "$out" | /usr/bin/python3 -c "import json,sys; print(json.load(sys.stdin).get('status',''))" 2>/dev/null || true)
  if [[ "$verdict" != "Accepted" ]]; then
    echo "$out"
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE"
    echo "NOTARIZATION FAILED ($verdict)"
    exit 1
  fi
  echo "Notarized: $id"
}

# ---------- Local build: this Mac's chip, ad-hoc signed ----------
if [[ "$MODE" != "--signed" ]]; then
  compile .build
  assemble .build/release/YoureMuted .build
  sign_sparkle -
  # Pin the designated requirement to the bundle ID so macOS privacy permissions survive rebuilds.
  codesign --force --sign - --identifier "$BUNDLE_ID" -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
  echo "Built $APP"
  if [[ "$MODE" == "--install" ]]; then
    pkill -x YoureMuted 2>/dev/null || true
    sleep 0.5
    rm -rf "$HOME/Applications/You're Muted.app"
    # Most Macs have no ~/Applications folder. Without it, cp would copy the app to a bundle named "Applications".
    mkdir -p "$HOME/Applications"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/You're Muted.app"
    echo "Installed and launched ~/Applications/You're Muted.app"
  fi
  exit 0
fi

# ---------- Signed download: universal, Developer ID, notarized, in a .dmg ----------
NOTARIZE=1
[[ "${2:-}" == "--no-notarize" ]] && NOTARIZE=0
NOTARY_PROFILE="${NOTARY_PROFILE:-youre-muted}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
if [[ -z "$IDENTITY" ]]; then
  if (( NOTARIZE )); then
    echo "No \"Developer ID Application\" certificate in the keychain. See the top of this file."
    exit 1
  fi
  IDENTITY="-"   # dry run without a certificate: ad-hoc, so only the shape of the build is checked
  echo "No Developer ID certificate: dry run signs ad-hoc"
fi
if (( NOTARIZE )) && ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" > /dev/null 2>&1; then
  echo "No notarytool profile named $NOTARY_PROFILE in the keychain. See the top of this file."
  exit 1
fi

# 1. One binary for Apple silicon and one for Intel, joined into a universal binary.
compile .build-arm64 --triple arm64-apple-macosx14.0
compile .build-x86_64 --triple x86_64-apple-macosx14.0
mkdir -p build
lipo -create .build-arm64/release/YoureMuted .build-x86_64/release/YoureMuted -output build/YoureMuted-universal
echo "Universal binary: $(lipo -archs build/YoureMuted-universal)"
assemble build/YoureMuted-universal .build-arm64

# 2. Sign: Sparkle first, then the app with hardened runtime, secure timestamp, the Apple Events
#    entitlement. With a Developer ID the default designated requirement (bundle ID + team) keeps
#    privacy permissions across updates.
sign_sparkle "$IDENTITY"
if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --options runtime --entitlements Resources/YoureMuted.entitlements \
    --identifier "$BUNDLE_ID" --sign - "$APP"
else
  codesign --force --options runtime --timestamp --entitlements Resources/YoureMuted.entitlements \
    --identifier "$BUNDLE_ID" --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
echo "Signed with: $IDENTITY"

# 3. Notarize the app itself and staple its ticket, so the app opens offline after it leaves the .dmg.
if (( NOTARIZE )); then
  ditto -c -k --keepParent "$APP" build/app-for-notary.zip
  notarize build/app-for-notary.zip
  xcrun stapler staple "$APP"
fi

# 4. The .dmg: the app next to a link to /Applications, so the window says "drag me there".
if (( NOTARIZE )); then OUTDIR=../dist; else OUTDIR=build; fi
mkdir -p "$OUTDIR"
DMG="$OUTDIR/YoureMuted-$VERSION.dmg"
STAGE=build/dmg-stage
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
if diskutil image create from --help > /dev/null 2>&1; then   # macOS 27 and later
  diskutil image create from --format UDZO --volumeName "You're Muted $VERSION" "$STAGE" "$DMG" > /dev/null
else
  hdiutil create -volname "You're Muted $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" > /dev/null
fi
if [[ "$IDENTITY" != "-" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
fi

# 5. Notarize and staple the .dmg, then check it the way Gatekeeper will.
if (( NOTARIZE )); then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl -a -t open --context context:primary-signature -vv "$DMG"
  spctl -a -t exec -vv "$APP"
fi
echo "Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
shasum -a 256 "$DMG"

# 6. The update feed: a notarized release adds itself to appcast.xml, signed with the EdDSA key in
#    the login keychain. The release command commits appcast.xml with the release.
if (( NOTARIZE )); then
  /usr/bin/python3 appcast.py "$DMG" "$VERSION" "$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)"
fi
