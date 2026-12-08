#!/usr/bin/env bash
set -euo pipefail

# Builds Prune via SwiftPM and packages it into a runnable macOS .app bundle
# (`.build/Prune.app`) with LSUIElement=true and a stable bundle ID so macOS
# Accessibility permissions stay attached cleanly.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}" # pass "release" for optimized build
APP_NAME="Prune"
APP_BUNDLE="$ROOT_DIR/.build/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: Prune.app can only be built on macOS (detected $(uname -s))." >&2
    exit 1
fi

echo "==> Checking Swift toolchain..."
swift --version

echo "==> Building ${APP_NAME} (${CONFIG})..."
cd "$ROOT_DIR"
swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "error: expected executable at $BIN_PATH" >&2
    exit 1
fi

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

# Sign with a local Apple Development / Developer ID identity if provided,
# otherwise ad-hoc sign with a stable designated requirement for com.prune.app.
SIGN_IDENTITY="${PRUNE_SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> Ad-hoc signing ${APP_BUNDLE} (set PRUNE_SIGN_IDENTITY for persistent TCC grants across rebuilds)..."
    codesign --force --deep --sign - --identifier com.prune.app "$APP_BUNDLE"
else
    echo "==> Signing ${APP_BUNDLE} with identity '${SIGN_IDENTITY}'..."
    codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "==> Built: $APP_BUNDLE"
cat <<'NOTE'

Tips:
  - Launch with:  ./Scripts/run.sh
  - Or open in Xcode: open Package.swift
  - If macOS Accessibility shows Prune checked after an ad-hoc rebuild but stops
    reading text (stale TCC signature), run:
        tccutil reset Accessibility com.prune.app
    and re-enable Prune in System Settings -> Privacy & Security -> Accessibility.
NOTE
