#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Deskhand"
BUNDLE_ID="com.teziovsky.deskhand"
BUILD_APP="build/${APP_NAME}.app"
INSTALL_PATH="/Applications/${APP_NAME}.app"
OPEN_AFTER=false

usage() {
	cat <<USAGE
Usage: $(basename "$0") [options]

Build a Release .app and install it to ${INSTALL_PATH}.
The running copy is quit first; it keeps its Accessibility grant (same signature).

Options:
  --open    Launch the app after installing
  -h, --help
USAGE
}

while [[ $# -gt 0 ]]; do
	case "$1" in
	--open)
		OPEN_AFTER=true
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		echo "Unknown option: $1" >&2
		usage >&2
		exit 1
		;;
	esac
done

echo "Building ${APP_NAME} (Release)..."
bash scripts/build-app.sh release

if [[ ! -d "$BUILD_APP" ]]; then
	echo "Build failed: ${BUILD_APP} not found" >&2
	exit 1
fi

echo "Quitting the running copy..."
osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
sleep 1

echo "Installing to ${INSTALL_PATH}..."
# Replace the bundle as a whole so no file from an older build is left inside it.
if [[ -d "$INSTALL_PATH" ]]; then
	trash "$INSTALL_PATH"
fi
ditto "$BUILD_APP" "$INSTALL_PATH"

echo "Installed ${INSTALL_PATH}"

# Let the system pick up the Service.
/System/Library/CoreServices/pbs -update || true

if [[ "$OPEN_AFTER" == true ]]; then
	open "$INSTALL_PATH"
fi
