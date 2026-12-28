#!/bin/bash
# Signs a notarized DMG for Sparkle and writes appcast.xml next to it.
#
# Usage: scripts/make-appcast.sh LiveTranslate-1.1.0.dmg TAG
#   TAG is the GitHub release the DMG and appcast.xml are attached to.
# The EdDSA private key is read from the login Keychain account "livebuddy".
set -euo pipefail

fail() { echo "error: $1" >&2; exit 1; }

[ $# -eq 2 ] || fail "usage: scripts/make-appcast.sh DMG TAG"
DMG="$1"
TAG="$2"
REPO="IFA-AP-01/gemini-live-translate-macos"
FEED="https://github.com/$REPO/releases/latest/download/appcast.xml"

[ -f "$DMG" ] || fail "DMG not found: $DMG"
xcrun stapler validate -q "$DMG" || fail "the DMG is not notarized and stapled"

GENERATE="$(find "$HOME/Library/Developer/Xcode/DerivedData" -type f -perm -111 \
  -path '*/LiveBuddy-*/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast' -print -quit 2>/dev/null || true)"
[ -x "$GENERATE" ] || fail "generate_appcast not found; build LiveBuddy in Xcode once"

build_number() { sed -n 's:.*<sparkle\:version>\([0-9.]*\)</sparkle\:version>.*:\1:p' | head -1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$DMG" "$WORK/"
"$GENERATE" --account livebuddy --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --maximum-deltas 0 -o "$WORK/appcast.xml" "$WORK"
grep -q 'sparkle:edSignature=' "$WORK/appcast.xml" || fail "the update is not signed; check SUPublicEDKey and the Keychain key"

NEW="$(build_number < "$WORK/appcast.xml")"
LIVE="$( (curl -fsL "$FEED" 2>/dev/null || true) | build_number)"
[ "$NEW" -gt "${LIVE:-1}" ] || fail "build $NEW must be higher than the released build ${LIVE:-1}; raise CURRENT_PROJECT_VERSION"

OUT="$(dirname "$DMG")/appcast.xml"
cp "$WORK/appcast.xml" "$OUT"
echo "Wrote $OUT (build $NEW). Attach it and the DMG to release $TAG:"
echo "  gh release upload $TAG \"$DMG\" \"$OUT\" --repo $REPO"
