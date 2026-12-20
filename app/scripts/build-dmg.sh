#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR"

if [[ ! -d "$APP_DIR/dist/Taper.app" ]]; then
    ./scripts/build-app.sh
fi

ARCH="${TAPER_ARCH:-$(uname -m)}"
DMG_STAGE="$(mktemp -d)"
DMG_OUT="$APP_DIR/dist/Taper-${ARCH}.dmg"

cp -R "$APP_DIR/dist/Taper.app" "$DMG_STAGE/Taper.app"
ln -s /Applications "$DMG_STAGE/Applications"

rm -f "$DMG_OUT"
echo "==> Packaging $DMG_OUT..."
hdiutil create -volname "Taper" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT" >/dev/null
rm -rf "$DMG_STAGE"

echo "==> DMG ready: $DMG_OUT"
