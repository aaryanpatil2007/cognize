#!/bin/zsh
# Cognize installer — builds the app and installs it into /Applications.
# Usage:  ./install.sh
set -e
cd "$(dirname "$0")"

echo "▸ Building Cognize (release)…"
swift build -c release

APP="Cognize.app"
echo "▸ Assembling $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Cognize "$APP/Contents/MacOS/Cognize"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/logo.png "$APP/Contents/Resources/logo.png"
mkdir -p "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"

# Create a stable self-signed identity so macOS keeps Screen Recording / Mic /
# Accessibility permissions across future rebuilds.
IDENTITY="Cognize Self-Signed"
if ! security find-identity -p codesigning | grep -q "$IDENTITY"; then
    echo "▸ Creating a local signing certificate ($IDENTITY)…"
    TMP=$(mktemp -d)
    cat > "$TMP/cert.conf" <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions = codesign
prompt = no
[ dn ]
CN = Cognize Self-Signed
[ codesign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF
    openssl req -x509 -newkey rsa:2048 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
        -days 3650 -nodes -config "$TMP/cert.conf" >/dev/null 2>&1
    openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" \
        -passout pass:cognize -name "$IDENTITY" -legacy \
        -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 >/dev/null 2>&1
    security import "$TMP/id.p12" -k ~/Library/Keychains/login.keychain-db \
        -P cognize -T /usr/bin/codesign >/dev/null 2>&1
    rm -rf "$TMP"
fi

echo "▸ Signing…"
codesign --force --deep --sign "$IDENTITY" "$APP" 2>/dev/null \
    || codesign --force --deep --sign - "$APP"

echo "▸ Installing to /Applications…"
rm -rf "/Applications/$APP"
cp -R "$APP" "/Applications/$APP"

echo ""
echo "✓ Cognize installed to /Applications."
echo "  Requirements: Ollama running with a vision model, e.g."
echo "     brew install ollama && ollama serve & ollama pull qwen2.5vl:7b"
echo ""
echo "  Opening Cognize…"
open "/Applications/$APP"
