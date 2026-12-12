#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:?Usage: release_dmg.sh <App.app> <Version> [OutputDir]}"
VERSION="${2:-1.0.0}"
OUT_DIR="${3:-dist}"

APP_NAME="$(basename "$APP_PATH" .app)"
ARCH="$(uname -m)"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
DMG_PATH="${OUT_DIR}/${DMG_NAME}"

mkdir -p "$OUT_DIR"

if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
  echo "==> Signing $APP_PATH with $DEVELOPER_ID_APP..."
  codesign --force --deep --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "$APP_PATH"
fi

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT

cp -R "$APP_PATH" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"
echo "==> Creating $DMG_PATH..."
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"

if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID_APP" "$DMG_PATH"
fi

if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
  echo "==> Notarizing $DMG_PATH..."
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
fi

echo "==> SHA256:"
shasum -a 256 "$DMG_PATH"
