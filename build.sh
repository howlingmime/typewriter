#!/bin/zsh
# Builds Typewriter.app next to this script.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Typewriter.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Typewriter" "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp Resources/*.ttf Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force -s - "$APP" >/dev/null 2>&1 || true
echo "Built $PWD/$APP"
