#!/bin/zsh
# Builds "You're Muted.app" (ad-hoc signed). Pass --install to copy it to ~/Applications and relaunch.
set -euo pipefail
cd "$(dirname "$0")"

if ! swift build -c release > .build-log.txt 2>&1; then
  grep -E "error:" -A3 .build-log.txt | head -60
  echo "BUILD FAILED"
  exit 1
fi
echo "Compiled ($(grep -c 'warning:' .build-log.txt || true) warnings)"

APP="build/You're Muted.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/YoureMuted "$APP/Contents/MacOS/YoureMuted"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Pin the designated requirement to the bundle ID so macOS privacy permissions survive rebuilds.
codesign --force --sign - --identifier com.jjrefling.youremuted \
  -r='designated => identifier "com.jjrefling.youremuted"' "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x YoureMuted 2>/dev/null || true
  sleep 0.5
  rm -rf "$HOME/Applications/You're Muted.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/You're Muted.app"
  echo "Installed and launched ~/Applications/You're Muted.app"
fi
