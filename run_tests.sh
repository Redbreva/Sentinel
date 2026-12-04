#!/bin/zsh
# Runs the tests (optimised: the scripted runs draw over 7,000 frames) with SwiftPM's build
# folder outside iCloud Drive, beside the app bundle_app.sh builds. Extra arguments go to swift test.
set -euo pipefail
cd "$(dirname "$0")"
BUILD_DIR="${SENTINEL_BUILD_DIR:-$HOME/Developer/Builds/Sentinel}"
mkdir -p "$BUILD_DIR"
swift test -c release --scratch-path "$BUILD_DIR/.build" "$@"
