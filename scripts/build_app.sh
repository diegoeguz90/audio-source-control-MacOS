#!/usr/bin/env bash
set -euo pipefail

CONFIGURATION="${1:-release}"
APP_NAME="AudioSourceControl"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Compilando $APP_NAME ($CONFIGURATION)..."
swift build --package-path "$ROOT_DIR" -c "$CONFIGURATION"

BIN_PATH="$(swift build --package-path "$ROOT_DIR" -c "$CONFIGURATION" --show-bin-path)/${APP_NAME}"

if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: No se encontró el binario en $BIN_PATH"
    exit 1
fi

echo "==> Empaquetando ${APP_NAME}.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
chmod +x "$MACOS_DIR/$APP_NAME"

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "==> Firmando bundle con identidad: $SIGN_IDENTITY..."
codesign --force --deep --sign "$SIGN_IDENTITY" \
    --entitlements "$ROOT_DIR/Resources/AudioSourceControl.entitlements" \
    "$APP_BUNDLE"

echo "==> Listo: $APP_BUNDLE"
echo "    Para ejecutar: open \"$APP_BUNDLE\""
