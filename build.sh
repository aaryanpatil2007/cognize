#!/bin/zsh
# Build Glance.app — a proper bundle so macOS grants Screen Recording
# permission to the app itself (not your terminal).
set -e
cd "$(dirname "$0")"

swift build -c release

APP=Glance.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Glance "$APP/Contents/MacOS/Glance"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"

echo "Built $PWD/$APP"
echo "Run:  open $APP"
