#!/usr/bin/env bash
# Builds OpenTile.app into ./build. Usage: scripts/build-app.sh [--universal]
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [[ "${1:-}" == "--universal" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}" --show-bin-path)"

APP="build/OpenTile.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/OpenTile" "$APP/Contents/MacOS/OpenTile"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature so macOS can track the Accessibility permission.
# (Re-signing a new build makes macOS ask for the permission again.)
codesign --force --deep --sign "${CODESIGN_IDENTITY:--}" "$APP"

echo "Built $APP"
echo "Install with: cp -R $APP /Applications/ && open /Applications/OpenTile.app"
