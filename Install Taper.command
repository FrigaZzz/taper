#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$REPO_DIR/app"

clear
echo "=========================================================="
echo "  Taper — Native macOS Per-App Audio Mixer (Apple Silicon)"
echo "  MIT Open Source · Zero Drivers · Zero Telemetry"
echo "=========================================================="
echo ""

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: Taper must be compiled and run on macOS 14.2+."
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Xcode Command Line Tools are required to compile Taper natively on your Mac."
    echo "Installing Command Line Tools now (follow the macOS prompt, then re-run this file)..."
    xcode-select --install || true
    exit 1
fi

CHIP="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m)"
MACOS_VER="$(sw_vers -productVersion)"
echo "Host Mac:  $CHIP ($(uname -m))"
echo "macOS:     $MACOS_VER"
echo ""

cd "$APP_DIR"

echo "[1/5] Running verification gate (boundaries, entitlements, unit tests)..."
./scripts/verify.sh
echo ""

echo "[2/5] Compiling Apple Silicon (arm64) release Taper.app..."
TAPER_ARCH=arm64 ./scripts/build-app.sh
echo ""

echo "[3/5] Building dev autonomous tools (taper-mcp, taper-tone-gen, taper-probe)..."
swift build --product taper-mcp --product taper-tone-gen --product taper-probe
echo ""

echo "[4/5] Creating drag-to-Applications DMG (dist/Taper-arm64.dmg)..."
TAPER_ARCH=arm64 ./scripts/build-dmg.sh
echo ""

echo "[5/5] Installing Taper.app into /Applications and launching..."
rm -rf /Applications/Taper.app
cp -R "$APP_DIR/dist/Taper.app" /Applications/Taper.app
xattr -dr com.apple.quarantine /Applications/Taper.app 2>/dev/null || true

echo ""
echo "=========================================================="
echo "  Taper is installed at /Applications/Taper.app!"
echo "  • DMG installer:     $APP_DIR/dist/Taper-arm64.dmg"
echo "  • Dev MCP server:    $APP_DIR/.build/debug/taper-mcp"
echo "  • Config file:       ~/.config/taper/config.json"
echo ""
echo "  Note: On first launch, macOS will ask for"
echo "  'System Audio Recording Only' (NOT microphone)."
echo "  Approve it in System Settings -> Privacy & Security."
echo "=========================================================="
echo ""

open /Applications/Taper.app
read -r -p "Press Enter to close this installer window..."
