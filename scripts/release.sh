#!/bin/bash
# Builds, notarizes and packages a release, then uploads it as a GitHub draft. It never publishes.
#
# Usage: scripts/release.sh NOTES.md [--no-upload]
#   NOTES.md      release notes, used as the body of the GitHub release
#   --no-upload   stop after creating the DMG and appcast.xml
# Commit and push the version bump to main first. The tag is MARKETING_VERSION. Output goes to build/release/VERSION.
# Notarization uses the notarytool Keychain profile "livebuddy"; set NOTARY_PROFILE to use another one.
set -euo pipefail

REPO="IFA-AP-01/gemini-live-translate-macos"
IDENTITY="Developer ID Application: Le Duc Thang (43W6X55RFR)"
TEAM="43W6X55RFR"
PROFILE="${NOTARY_PROFILE:-livebuddy}"

fail() { echo "error: $1" >&2; exit 1; }
step() { echo "==> $1"; }

NOTES=""
UPLOAD=1
for arg in "$@"; do
  case "$arg" in
    --no-upload) UPLOAD=0 ;;
    -*) fail "unknown option $arg" ;;
    *) [ -z "$NOTES" ] || fail "usage: scripts/release.sh NOTES.md [--no-upload]"; NOTES="$arg" ;;
  esac
done
[ -s "$NOTES" ] || fail "usage: scripts/release.sh NOTES.md [--no-upload]"
NOTES="$(cd "$(dirname "$NOTES")" && pwd)/$(basename "$NOTES")"
cd "$(dirname "$0")/.."

step "Checking"
command -v create-dmg >/dev/null || fail "create-dmg not found (brew install create-dmg)"
security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\"" || fail "certificate not found: $IDENTITY"
[ -z "$(git status --porcelain)" ] || fail "commit or remove local changes first"
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD must match origin/main; pull or push first"
COMMIT="$(git rev-parse HEAD)"

SETTINGS="$(xcodebuild -project LiveBuddy.xcodeproj -target LiveBuddy -configuration Release -showBuildSettings 2>/dev/null)"
setting() { sed -n "s/^ *$1 = //p" <<<"$SETTINGS" | head -1; }
VERSION="$(setting MARKETING_VERSION)"
BUILD="$(setting CURRENT_PROJECT_VERSION)"
[ -n "$VERSION" ] && [ -n "$BUILD" ] || fail "cannot read the version from the project"
[ -z "$(git ls-remote --tags origin "refs/tags/$VERSION")" ] || fail "$VERSION is already released; raise MARKETING_VERSION and CURRENT_PROJECT_VERSION"
if [ "$UPLOAD" = 1 ]; then
  RELEASES="$(gh release list --repo "$REPO" --limit 100 --json tagName --jq '.[].tagName')" || fail "cannot read GitHub releases; run gh auth login"
  ! grep -qxF "$VERSION" <<<"$RELEASES" || fail "a draft for $VERSION already exists; delete it on GitHub first"
fi
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
  || fail "notarytool profile \"$PROFILE\" is missing or not working; see docs/release.md"

OUT="$PWD/build/release/$VERSION"
[ ! -e "$OUT" ] || fail "$OUT already exists; move or delete it first"
mkdir -p "$OUT"
ARCHIVE="$OUT/LiveBuddy.xcarchive"
APP="$OUT/export/LiveBuddy.app"
DMG="$OUT/LiveTranslate-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

notarize() {
  local result status
  result="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --timeout 30m --output-format json)" \
    || fail "notarization failed: $result"
  status="$(plutil -extract status raw - <<<"$result")"
  [ "$status" = Accepted ] || fail "notarization status $status; run: xcrun notarytool log $(plutil -extract id raw - <<<"$result") --keychain-profile $PROFILE"
}

step "Archiving $VERSION ($BUILD)"
xcodebuild archive -project LiveBuddy.xcodeproj -scheme LiveBuddy -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM" PROVISIONING_PROFILE_SPECIFIER= \
  > "$OUT/archive.log" 2>&1 || fail "archive failed; see $OUT/archive.log"

step "Exporting with Developer ID"
cat > "$WORK/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>$IDENTITY</string>
  <key>teamID</key><string>$TEAM</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" -exportOptionsPlist "$WORK/ExportOptions.plist" \
  > "$OUT/export.log" 2>&1 || fail "export failed; see $OUT/export.log"
codesign --verify --deep --strict "$APP"

step "Notarizing the app"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$WORK/app.zip"
notarize "$WORK/app.zip"
xcrun stapler staple -q "$APP"

step "Creating the DMG"
mkdir "$WORK/dmg"
ditto "$APP" "$WORK/dmg/LiveBuddy.app"
create-dmg --volname "Live Translate" --window-size 540 360 --icon-size 128 --icon LiveBuddy.app 140 170 \
  --app-drop-link 400 170 --hide-extension LiveBuddy.app --codesign "$IDENTITY" "$DMG" "$WORK/dmg" \
  > "$OUT/dmg.log" 2>&1 || fail "create-dmg failed; see $OUT/dmg.log"

step "Notarizing the DMG"
notarize "$DMG"
xcrun stapler staple -q "$DMG"
spctl -a -t open --context context:primary-signature "$DMG" || fail "Gatekeeper rejected the DMG"

step "Creating appcast.xml"
scripts/make-appcast.sh "$DMG" "$VERSION" >/dev/null

if [ "$UPLOAD" = 0 ]; then
  echo "Done: $OUT"
  exit 0
fi

step "Uploading the draft"
gh release create "$VERSION" "$DMG" "$OUT/appcast.xml" --repo "$REPO" --draft --target "$COMMIT" \
  --title "$VERSION" --notes-file "$NOTES"
echo "Install the DMG and test it, then publish with:"
echo "  gh release edit $VERSION --repo $REPO --draft=false --latest"
