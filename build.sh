#!/bin/bash
# Builds Tweetlight from Sources and installs it to ~/Applications.
# Install or update:  bash build.sh
# Remove:             bash build.sh --uninstall
set -euo pipefail
cd "$(dirname "$0")"

APP="$HOME/Applications/Tweetlight.app"
LOG="$PWD/build-log.txt"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "This only runs on a Mac."; exit 1
fi

if [ "${1:-}" = "--uninstall" ]; then
  pkill -x Tweetlight || true
  rm -rf "$APP"
  echo "Tweetlight removed. Your settings are kept in case you reinstall."
  exit 0
fi

if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then
  echo "Tweetlight needs macOS 14 (Sonoma) or newer."; exit 1
fi

if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's free Command Line Tools are missing. Opening their installer."
  echo "When it finishes, run this script again."
  xcode-select --install || true
  exit 1
fi

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
NEW="$BUILD/Tweetlight.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"
cp Info.plist "$NEW/Contents/Info.plist"
cp AppIcon.icns "$NEW/Contents/Resources/AppIcon.icns"

FILES=()
while IFS= read -r -d '' file; do FILES+=("$file"); done < <(find Sources -name '*.swift' -print0)

echo "Building Tweetlight. This can take a minute."
if ! xcrun swiftc -O -wmo -swift-version 5 -parse-as-library -module-name Tweetlight \
    -target "$(uname -m)-apple-macos14.0" \
    -o "$NEW/Contents/MacOS/Tweetlight" "${FILES[@]}" >"$LOG" 2>&1; then
  grep "error:" "$LOG" || cat "$LOG"
  echo
  echo "Build failed. Your installed version was not changed."
  echo "Full details: $LOG"
  exit 1
fi
# The hardened runtime stops other programs loading code into Tweetlight, which matters
# because it can have Accessibility access. If this Mac refuses it, sign the plain way.
if ! codesign --force --options runtime --entitlements Tweetlight.entitlements --sign - "$NEW" 2>>"$LOG"; then
  codesign --force --sign - "$NEW"
fi

pkill -x Tweetlight || true
# The app used to be called MyIsland: remove that copy so only one runs.
pkill -x MyIsland || true
rm -rf "$HOME/Applications/MyIsland.app"
mkdir -p "$HOME/Applications"
rm -rf "$APP"
mv "$NEW" "$APP"
sleep 1
open "$APP"
echo "Done. Tweetlight is running. Move the pointer to the notch (top centre of the screen)."
