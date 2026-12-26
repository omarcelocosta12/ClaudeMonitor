#!/bin/bash
# Builds dist/ClaudeMonitor.app. Set SIGN_IDENTITY to a "Developer ID Application" identity for distribution.
# Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
IDENTITY="${SIGN_IDENTITY:--}"
APP="dist/ClaudeMonitor.app"

swift build -c "$CONFIG" --product ClaudeMonitor
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ClaudeMonitor" "$APP/Contents/MacOS/"
for bundle in "$BIN"/*.bundle; do [ -e "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"; done
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

ARGS=(--force --options runtime --sign "$IDENTITY")
[ "$IDENTITY" = "-" ] || ARGS+=(--timestamp)
codesign "${ARGS[@]}" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP $VERSION ($BUILD), signed with: $IDENTITY"
