#!/bin/bash
# Pulls the latest Stickist from GitHub, builds it, and installs it into Applications.
# Usage: ~/Developer/Stickist/scripts/update.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "→ Getting the latest version…"
git pull --ff-only || echo "  (Couldn't pull from GitHub, so building the copy on this Mac. In GitHub Desktop: Fetch, then Pull.)"

echo "→ Building (about a minute)…"
xcodebuild -project Stickist.xcodeproj -target Stickist -configuration Release SYMROOT="$PWD/build" -quiet build

echo "→ Installing into Applications…"
osascript -e 'quit app "Stickist"' >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Stickist.app
cp -R build/Release/Stickist.app /Applications/
open /Applications/Stickist.app

version=$(defaults read /Applications/Stickist.app/Contents/Info CFBundleShortVersionString)
echo "✓ Stickist $version is installed and running."
