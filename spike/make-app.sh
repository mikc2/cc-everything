#!/bin/sh
# Builds CaptionSpike.app, so that the capture permission belongs to the app and not to the terminal.
# Rebuilding changes the ad-hoc signature, and macOS then asks for permission again.
set -eu
cd "$(dirname "$0")"
swift build -c release
app=.build/CaptionSpike.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/captions" "$app/Contents/MacOS/captions"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
