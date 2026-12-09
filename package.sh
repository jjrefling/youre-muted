#!/bin/sh
# Builds the Chrome Web Store zip from extension/ into dist/.
set -eu
cd "$(dirname "$0")/extension"
version=$(python3 -c "import json; print(json.load(open('manifest.json'))['version'])")
mkdir -p ../dist
out="../dist/youre-muted-$version.zip"
rm -f "$out"
zip -q -X "$out" manifest.json background.js content.js popup.html popup.css popup.js \
  icons/icon16.png icons/icon32.png icons/icon48.png icons/icon128.png
echo "Built dist/youre-muted-$version.zip"
