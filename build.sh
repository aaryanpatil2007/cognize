#!/bin/zsh
# Build Cognize.app — a proper bundle so macOS grants Screen Recording
# permission to the app itself (not your terminal).
set -e
cd "$(dirname "$0")"

swift build -c release

APP=Cognize.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Cognize "$APP/Contents/MacOS/Cognize"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/logo.png "$APP/Contents/Resources/logo.png"
mkdir -p "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"

# Sign with the stable self-signed "Cognize Self-Signed" identity if present,
# so macOS keeps Screen Recording / Mic / Accessibility grants across rebuilds.
# Falls back to ad-hoc signing (permissions reset each build) if it's missing.
if security find-identity -p codesigning | grep -q "Cognize Self-Signed"; then
    codesign --force --deep --sign "Cognize Self-Signed" "$APP"
    echo "Signed with stable identity — permissions will persist."
else
    codesign --force --deep --sign - "$APP"
    echo "Ad-hoc signed (no stable identity found)."
fi

echo "Built $PWD/$APP"
echo "Run:  open $APP"
