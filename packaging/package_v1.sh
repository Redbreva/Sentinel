#!/bin/zsh
# Builds the two v1 player downloads from a git tag, outside iCloud Drive:
#   ~/Developer/Builds/Sentinel/dist/Sentinel-v<version>-Python.zip
#   ~/Developer/Builds/Sentinel/dist/Sentinel-v<version>-Rust-macOS-arm64.zip
#   ~/Developer/Builds/Sentinel/dist/SHA256SUMS-v<version>.txt
# Usage: packaging/package_v1.sh 1.0 [tag]   (tag defaults to v<version>)
# SENTINEL_BUILD_DIR=<dir> to build somewhere else.
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:?usage: package_v1.sh VERSION [TAG]}"
TAG="${2:-v$VERSION}"
PY="Sentinel-v${VERSION}-Python"
RS="Sentinel-v${VERSION}-Rust-macOS-arm64"
BUILD_DIR="${SENTINEL_BUILD_DIR:-$HOME/Developer/Builds/Sentinel}"
DIST="$BUILD_DIR/dist"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src"
mkdir -p "$SRC"
git archive --format=tar "$TAG" | tar -x -C "$SRC"

# --- Python: the game in PYTHON/, the launcher and docs at the top ----------
# (the game keeps its records in SAVES/ beside PYTHON/)
mkdir -p "$WORK/$PY/PYTHON"
cp -R "$SRC/PYTHON/sentinel" "$SRC/PYTHON/main.py" "$SRC/PYTHON/requirements.txt" "$WORK/$PY/PYTHON/"
cp "$SRC/packaging/Play Sentinel.command" "$WORK/$PY/"
chmod +x "$WORK/$PY/Play Sentinel.command"
cp "$SRC/packaging/README-Python.txt" "$WORK/$PY/README.txt"
cp "$SRC/CONTROLS.md" "$SRC/USER_GUIDE.pdf" "$WORK/$PY/"

# --- Rust: build, bundle as Sentinel.app, sign ---------------------------------
# The app keeps its records in SAVES/ beside the folder it is in, so it goes in
# Game/ and SAVES/ stays inside the download.
(cd "$SRC/RUST" && CARGO_TARGET_DIR="$BUILD_DIR/rust-target" cargo build --release --offline --quiet)
APP="$WORK/$RS/Game/Sentinel.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD_DIR/rust-target/release/bbc_sentinel" "$APP/Contents/MacOS/"
cp "$SRC/RUST/Acornsoft SENTINEL (Rust).app/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/"
sed -e 's#<string>Acornsoft SENTINEL (Rust)</string>#<string>Sentinel</string>#' \
    -e 's#<string>Acornsoft SENTINEL (1986 Rust)</string>#<string>Sentinel</string>#' \
    -e "s#<string>0.4.0</string>#<string>${VERSION}</string>#" \
    "$SRC/RUST/Acornsoft SENTINEL (Rust).app/Contents/Info.plist" > "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"
cp "$SRC/packaging/README-Rust.txt" "$WORK/$RS/README.txt"
cp "$SRC/CONTROLS.md" "$SRC/USER_GUIDE.pdf" "$WORK/$RS/"

# --- Zip ------------------------------------------------------------------------
mkdir -p "$DIST"
rm -f "$DIST/$PY.zip" "$DIST/$RS.zip" "$DIST/SHA256SUMS-v${VERSION}.txt"
(cd "$WORK" && ditto -c -k --norsrc --noextattr --keepParent "$PY" "$DIST/$PY.zip")
(cd "$WORK" && ditto -c -k --norsrc --noextattr --keepParent "$RS" "$DIST/$RS.zip")
(cd "$DIST" && shasum -a 256 "$PY.zip" "$RS.zip" > "SHA256SUMS-v${VERSION}.txt")
ls -l "$DIST"
cat "$DIST/SHA256SUMS-v${VERSION}.txt"
