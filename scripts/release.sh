#!/bin/bash
# Tests, builds, signs, notarizes and zips a release. Publishes nothing.
# Needs SIGN_IDENTITY, VERSION and a notarytool profile (NOTARY_PROFILE, default "infinitymonitor").
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a Developer ID Application identity}"
: "${VERSION:?Set VERSION, for example 1.0.0}"
export SIGN_IDENTITY VERSION
PROFILE="${NOTARY_PROFILE:-infinitymonitor}"
ZIP="dist/InfinityMonitor-$VERSION.zip"

[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
swift test
scripts/build-app.sh release
ditto -c -k --keepParent dist/InfinityMonitor.app "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple dist/InfinityMonitor.app
# Zip again so the download carries the stapled ticket.
rm "$ZIP"
ditto -c -k --keepParent dist/InfinityMonitor.app "$ZIP"
spctl --assess --type execute --verbose dist/InfinityMonitor.app
shasum -a 256 "$ZIP"
