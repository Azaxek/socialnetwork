#!/usr/bin/env bash
# Builds OpenTile.app into ./build.
# Usage: scripts/build-app.sh [--universal] [--dev]
#   --universal  Intel + Apple silicon binary
#   --dev        sign so that macOS keeps the Accessibility permission across rebuilds
#                (identifies the app by bundle ID only; use for local development)
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
DEV=0
for arg in "$@"; do
  case "$arg" in
    --universal) ARCH_FLAGS=(--arch arm64 --arch x86_64) ;;
    --dev) DEV=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}" --show-bin-path)"

APP="build/OpenTile.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/OpenTile" "$APP/Contents/MacOS/OpenTile"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so macOS can track the Accessibility permission.
# (Re-signing a new build makes macOS ask for the permission again.)
if [[ "$DEV" == 1 ]]; then
  codesign --force --deep --sign - \
    --requirements '=designated => identifier "io.github.opentile.OpenTile"' "$APP"
else
  codesign --force --deep --sign "${CODESIGN_IDENTITY:--}" "$APP"
fi

echo "Built $APP"
echo "Install with: cp -R $APP /Applications/ && open /Applications/OpenTile.app"
