#!/usr/bin/env bash
# Usage: scripts/build-app.sh [debug|release]   -> build/Deskhand.app
#
# SIGN_IDENTITY  codesigning identity; default: your "Apple Development" certificate, else an ad-hoc signature.
#                macOS ties the Accessibility permission to the signature, and an ad-hoc one changes with every
#                build, so with it the permission has to be granted again after each rebuild.
# UPDATE_FEED_URL, UPDATE_PUBLIC_KEY
#                where the app looks for new versions, and the key they are signed with. release.sh sets them;
#                without them the app does not update itself, so a build of your own is never replaced.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
APP="build/Deskhand.app"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    if security find-identity -v -p codesigning | grep -q '"Apple Development'; then
        SIGN_IDENTITY="Apple Development"
    else
        SIGN_IDENTITY="-"
        echo "No Apple Development certificate: signing ad hoc."
    fi
fi

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Deskhand" "$APP/Contents/MacOS/Deskhand"
# Debug symbols hold the paths of the Mac it was built on; a build for others leaves them out.
[[ "$CONFIG" == "release" ]] && strip -S "$APP/Contents/MacOS/Deskhand"
PLIST="$APP/Contents/Info.plist"
cp Support/Info.plist "$PLIST"
# Updates are compared by build number: one number to raise, not two.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")" "$PLIST"
if [[ -n "${UPDATE_FEED_URL:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $UPDATE_FEED_URL" \
        -c "Add :SUPublicEDKey string ${UPDATE_PUBLIC_KEY:?UPDATE_FEED_URL needs UPDATE_PUBLIC_KEY}" "$PLIST"
fi

# The updater. Its XPC services are only for sandboxed apps, which Deskhand is not.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"
cp -R "$BIN_DIR/Deskhand_DeskhandApp.bundle" "$APP/Contents/Resources/"

# Localized Services menu title ("Add Selected Files to Shelf").
for lproj in Support/*.lproj; do
    cp -R "$lproj" "$APP/Contents/Resources/"
done

# The licences of the code this app is built on must travel with every copy of it.
mkdir -p "$APP/Contents/Resources/Licenses"
# At the root of the repository: here that is two levels up, in the public one it is this directory.
LICENSE_FILE="LICENSE"
[[ -f "$LICENSE_FILE" ]] || LICENSE_FILE="../../LICENSE"
cp "$LICENSE_FILE" "$APP/Contents/Resources/Licenses/Deskhand-MIT.txt"
cp LICENSES/*.txt "$APP/Contents/Resources/Licenses/"

# App icon: compiles the Icon Composer bundle to Assets.car plus a fallback AppIcon.icns.
ICON_TMP="$(mktemp -d)"
xcrun actool Support/AppIcon.icon --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 26.0 --app-icon AppIcon \
    --output-partial-info-plist "$ICON_TMP/icon.plist" >/dev/null
rm -rf "$ICON_TMP"

# Notarization wants a secure timestamp, which only a Developer ID signature needs (it takes a network request).
TIMESTAMP="--timestamp=none"
[[ "$SIGN_IDENTITY" == "Developer ID Application"* ]] && TIMESTAMP="--timestamp"
SIGN=(codesign --force "$TIMESTAMP" --sign "$SIGN_IDENTITY")
# With the hardened runtime macOS loads only frameworks of the same team, and an ad-hoc signature has no team.
[[ "$SIGN_IDENTITY" == "-" ]] || SIGN+=(--options runtime)
# From the inside out: the app's signature covers the ones within.
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
"${SIGN[@]}" --entitlements Support/Deskhand.entitlements "$APP"
echo "Built $APP"
