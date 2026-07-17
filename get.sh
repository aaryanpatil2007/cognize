#!/bin/zsh
# Cognize one-line installer.
#   curl -fsSL https://raw.githubusercontent.com/aaryanpatil2007/cognize/main/get.sh | zsh
# Clones (or updates) the repo into ~/cognize, then builds and installs the app.
set -e

REPO="https://github.com/aaryanpatil2007/cognize.git"
DIR="$HOME/cognize"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "▸ Installing Xcode Command Line Tools (needed to build)…"
    xcode-select --install || true
    echo "  Re-run this installer once the Command Line Tools finish installing."
    exit 1
fi

if [ -d "$DIR/.git" ]; then
    echo "▸ Updating existing copy in $DIR…"
    git -C "$DIR" pull --ff-only
else
    echo "▸ Downloading Cognize to $DIR…"
    git clone "$REPO" "$DIR"
fi

cd "$DIR"
exec ./install.sh
