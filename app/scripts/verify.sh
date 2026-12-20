#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR"

STATIC_ONLY=false
if [[ "${1:-}" == "--static-only" ]]; then
    STATIC_ONLY=true
fi

echo "==> [1/4] Architectural import boundary check..."
if grep -rnE '^\s*import\s+(CoreAudio|AudioToolbox|AppKit|SwiftUI|IOKit)' Sources/TaperDomain; then
    echo "FAIL: TaperDomain must remain pure Swift (zero Apple UI/Audio/IOKit imports)." >&2
    exit 1
fi
if grep -rnE '^\s*import\s+(CoreAudio|AudioToolbox)' Sources/TaperApp; then
    echo "FAIL: TaperApp must not import CoreAudio or AudioToolbox directly." >&2
    exit 1
fi
if grep -rnE '^\s*import\s+(TaperHAL|TaperApp|CoreAudio|AudioToolbox)' Sources/TaperLab; then
    echo "FAIL: TaperLab must remain decoupled from TaperHAL, TaperApp, and CoreAudio." >&2
    exit 1
fi
echo "    OK: Hexagonal module boundaries verified."

echo "==> [2/4] Zero-network entitlement & bundle isolation check..."
if grep -qi 'network\.client' Resources/Taper.entitlements; then
    echo "FAIL: Taper.entitlements must NOT contain network client entitlements." >&2
    exit 1
fi
if grep -qE '^\s*cp\s+.*(taper-mcp|taper-tone-gen)' scripts/build-app.sh; then
    echo "FAIL: build-app.sh must never bundle dev binaries (taper-mcp / taper-tone-gen) into Taper.app." >&2
    exit 1
fi
echo "    OK: Zero-network & bundle isolation verified."

if [[ "$STATIC_ONLY" == "true" ]]; then
    echo "==> Static-only mode complete."
    exit 0
fi

echo "==> [3/4] Strict-concurrency Swift build..."
swift build -Xswiftc -strict-concurrency=complete

echo "==> [4/4] Running unit & domain test suites..."
swift test -Xswiftc -strict-concurrency=complete

echo "==> ALL CHECKS PASSED."
