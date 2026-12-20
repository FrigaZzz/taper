#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR"

ARCH="${TAPER_ARCH:-$(uname -m)}"
echo "==> Building TaperApp (release, arch=$ARCH)..."
swift build -c release --arch "$ARCH" --product TaperApp

BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"
BIN_PATH="$BIN_DIR/TaperApp"
APP_BUNDLE="$APP_DIR/dist/Taper.app"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/TaperApp"
cp "$APP_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Convert bundled 1024px PNG into native macOS AppIcon.icns using sips + iconutil
ICON_SRC="$APP_DIR/Resources/AppIcon_1024.png"
if [[ -f "$ICON_SRC" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "==> Generating AppIcon.icns..."
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
        sips -z $sz $sz "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
        dbl=$((sz * 2))
        sips -z $dbl $dbl "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    rm -rf "$(dirname "$ICONSET")"
fi

# Ad-hoc signatures change on every build, and macOS keys the System Audio Recording grant to
# that signature: each rebuild silently revokes it. Set TAPER_SIGN_IDENTITY (any code-signing
# certificate, even self-signed) to keep the grant across rebuilds.
SIGN_IDENTITY="${TAPER_SIGN_IDENTITY:--}"
echo "==> Signing with identity '$SIGN_IDENTITY' (zero network entitlements)..."
codesign --force --deep --sign "$SIGN_IDENTITY" --entitlements "$APP_DIR/Resources/Taper.entitlements" "$APP_BUNDLE"

echo "==> Verifying dev tools are excluded from release bundle..."
if [[ -e "$APP_BUNDLE/Contents/MacOS/taper-mcp" || -e "$APP_BUNDLE/Contents/MacOS/taper-tone-gen" ]]; then
    echo "FAIL: Dev binaries leaked into Taper.app!" >&2
    exit 1
fi

echo "==> Built: $APP_BUNDLE"
