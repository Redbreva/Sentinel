#!/bin/zsh
# Builds "Sentinel.app" (Swift) outside iCloud Drive, in
#   ~/Developer/Builds/Sentinel/Sentinel.app   (SENTINEL_BUILD_DIR=<dir> to change it)
# with SwiftPM's build folder beside it. Nothing is built in the repo: iCloud
# tags files with extended attributes that codesign refuses, and it makes
# conflict copies ("Sentinel 2.app") when a build replaces files it is syncing.
set -euo pipefail

cd "$(dirname "$0")"
BUILD_DIR="${SENTINEL_BUILD_DIR:-$HOME/Developer/Builds/Sentinel}"
mkdir -p "$BUILD_DIR"

BUILD_FLAGS=(${=SWIFT_BUILD_FLAGS:-} --scratch-path "$BUILD_DIR/.build")
swift build -c release "${BUILD_FLAGS[@]}"

BIN_DIR="$(swift build -c release --show-bin-path "${BUILD_FLAGS[@]}")"
BIN_PATH="$BIN_DIR/SentinelApp"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "Release binary not found at $BIN_PATH" >&2
    exit 1
fi

APP_NAME="Sentinel.app"
VERSION="2.4.0"
BUILD_NUM="5"

WORK="$(mktemp -d)"
APP="$WORK/$APP_NAME"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_PATH" "$APP/Contents/MacOS/SentinelApp"
chmod +x "$APP/Contents/MacOS/SentinelApp"
# The Hi-Res figures
cp -R "$BIN_DIR/Sentinel_SentinelApp.bundle" "$APP/Contents/Resources/"

mkdir -p assets
REFRAME="$HOME/Developer/BBCGameKit/Tools/reframe_icon.swift"
if [[ -f "assets/AppIcon_artwork.png" && -f "$REFRAME" ]]; then
    swift "$REFRAME" "assets/AppIcon_artwork.png" "assets/AppIcon.png"
elif [[ ! -f "assets/AppIcon.png" || "Sources/SentinelApp/Snapshot.swift" -nt "assets/AppIcon.png" || "$BIN_PATH" -nt "assets/AppIcon.png" ]]; then
    "$BIN_PATH" --icon "assets/AppIcon.png"
fi

if [[ ! -f "assets/AppIcon.icns" || "assets/AppIcon.png" -nt "assets/AppIcon.icns" ]]; then
    ICONSET="$WORK/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
        sips -s format png -z "$sz" "$sz" "assets/AppIcon.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
        sz2=$((sz * 2))
        sips -s format png -z "$sz2" "$sz2" "assets/AppIcon.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "assets/AppIcon.icns"
fi
cp "assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>SentinelApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>uk.co.redbreva.sentinel</string>
    <key>CFBundleDisplayName</key>
    <string>Sentinel</string>
    <key>CFBundleName</key>
    <string>Sentinel</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.strategy-games</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Outclimb and absorb the watchful Sentinel across 10,000 landscapes in Geoff Crammond's 1986 strategy classic.</string>
    <key>GCSupportedGameControllers</key>
    <array>
        <dict>
            <key>ProfileName</key>
            <string>ExtendedGamepad</string>
        </dict>
    </array>
    <key>GCSupportsControllerUserInteraction</key>
    <true/>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"
xattr -cr "$APP"
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/SentinelApp" --check

rm -rf "$BUILD_DIR/$APP_NAME"
ditto --norsrc --noextattr "$APP" "$BUILD_DIR/$APP_NAME"
rm -rf "$WORK"

echo "Built $BUILD_DIR/$APP_NAME"
