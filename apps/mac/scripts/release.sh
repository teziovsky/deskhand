#!/usr/bin/env bash
# Builds, signs, notarizes and zips a copy other people can open: dist/Deskhand-<version>.zip
# and dist/appcast.xml, the file installed copies read to find it.
# It uploads the app to Apple's notary service and nowhere else.
#
# What changed goes to release-notes/<version>.md first; the app shows it before updating.
# Publish the zip on GitHub as release v<version> before the appcast: the appcast points to it.
#
# Needs a paid Apple Developer account, once:
#   1. A "Developer ID Application" certificate (Xcode › Settings › Accounts › Manage Certificates).
#   2. A stored notary login:
#      xcrun notarytool store-credentials deskhand-notary --apple-id <id> --team-id <team>
#   3. The key updates are signed with, in the login keychain (Sparkle's generate_keys --account deskhand).
#      Installed copies accept only updates signed with it, so keep a backup (generate_keys -x <file>).
#
# SIGN_IDENTITY   default "Developer ID Application"
# NOTARY_PROFILE  default "deskhand-notary"
# DRY_RUN         1: everything but Apple's notary. Other people's Macs refuse what it makes, so never publish it.
set -euo pipefail
cd "$(dirname "$0")/.."

export SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${NOTARY_PROFILE:-deskhand-notary}"
APP="build/Deskhand.app"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
SPARKLE_ACCOUNT="deskhand"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Support/Info.plist)"
NOTES="release-notes/$VERSION.md"
export UPDATE_FEED_URL="https://deskhand.jakubsoboczynski.pl/appcast.xml"
export UPDATE_PUBLIC_KEY="CRa7vb/02+7RKQ5lFgsRvryHlatNb46/ZYq8YVGRsiQ="
DOWNLOADS="https://github.com/teziovsky/deskhand/releases/download/v$VERSION/"

fail() {
    echo "$1" >&2
    exit 1
}

[[ "$SIGN_IDENTITY" == "Developer ID Application"* ]] \
    || fail "SIGN_IDENTITY must be a Developer ID Application certificate: Apple does not notarize other signatures."
security find-identity -v -p codesigning | grep -qF "\"$SIGN_IDENTITY" \
    || fail "No \"$SIGN_IDENTITY\" certificate in the keychain. See the top of scripts/release.sh."
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
    || fail "No working notary login \"$NOTARY_PROFILE\". See the top of scripts/release.sh."
[[ -s "$NOTES" ]] || fail "Write what changed in $NOTES first."

swift package resolve
[[ "$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p)" == "$UPDATE_PUBLIC_KEY" ]] \
    || fail "The keychain does not hold the key updates are signed with. See the top of scripts/release.sh."

swift test
bash scripts/build-app.sh release
codesign --verify --deep --strict --verbose=2 "$APP"

ZIP="dist/Deskhand-$VERSION.zip"
mkdir -p dist

# Only an app Apple accepted gets into dist/; what is sent to the notary is thrown away.
UPLOAD_DIR="$(mktemp -d)"
trap 'rm -rf "$UPLOAD_DIR"' EXIT
if [[ "${DRY_RUN:-}" != "1" ]]; then
    UPLOAD="$UPLOAD_DIR/Deskhand-$VERSION.zip"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$UPLOAD"
    # notarytool also succeeds when the answer is "Rejected" or "Invalid", so the answer is read, not the exit code.
    RESULT="$(xcrun notarytool submit "$UPLOAD" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)"
    STATUS="$(plutil -extract status raw - <<<"$RESULT")"
    SUBMISSION="$(plutil -extract id raw - <<<"$RESULT")"
    if [[ "$STATUS" != "Accepted" ]]; then
        xcrun notarytool log "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fail "Apple did not notarize it: $STATUS."
    fi
    xcrun stapler staple "$APP"
fi
rm -f "$ZIP"
# With the ticket stapled to the app, so it also opens offline.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# What Gatekeeper will say on someone else's Mac.
[[ "${DRY_RUN:-}" == "1" ]] || spctl --assess --type execute --verbose "$APP"
shasum -a 256 "$ZIP"

# Only the newest version: every copy updates straight to it.
FEED_DIR="$UPLOAD_DIR/feed"
mkdir "$FEED_DIR"
cp "$ZIP" "$FEED_DIR/"
cp "$NOTES" "$FEED_DIR/Deskhand-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" --account "$SPARKLE_ACCOUNT" --embed-release-notes \
    --download-url-prefix "$DOWNLOADS" "$FEED_DIR"
cp "$FEED_DIR/appcast.xml" dist/appcast.xml
echo "Ready: $ZIP and dist/appcast.xml"
