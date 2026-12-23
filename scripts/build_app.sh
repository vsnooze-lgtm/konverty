#!/bin/bash
# Сборка .app-бандла «Конверты» из SwiftPM-пакета.
# Использование: ./scripts/build_app.sh [куда_установить.app]
set -euo pipefail
cd "$(dirname "$0")/.."

APP_DEST="${1:-$HOME/Applications/Конверты+.app}"
BUILD_DIR=".build/release"
NAME="Konverty"

echo "==> Сборка release"
swift build -c release

if [ ! -f "$BUILD_DIR/$NAME" ]; then
  echo "Не найден бинарник $BUILD_DIR/$NAME" >&2
  exit 1
fi

echo "==> Подготовка иконки"
TMP=$(mktemp -d)
swift scripts/make_icon.swift "$TMP/icon_1024.png" >/dev/null
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 64 128 256 512 1024; do
  sips -z $s $s "$TMP/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
done
# @2x варианты
cp "$ICONSET/icon_32x32.png"   "$ICONSET/icon_16x16@2x.png"
cp "$ICONSET/icon_64x64.png"   "$ICONSET/icon_32x32@2x.png"
cp "$ICONSET/icon_256x256.png" "$ICONSET/icon_128x128@2x.png"
cp "$ICONSET/icon_512x512.png" "$ICONSET/icon_256x256@2x.png"
cp "$ICONSET/icon_1024x1024.png" "$ICONSET/icon_512x512@2x.png"
rm -f "$ICONSET/icon_64x64.png" "$ICONSET/icon_1024x1024.png"
iconutil -c icns "$ICONSET" -o "$TMP/AppIcon.icns"

echo "==> Сборка бандла"
rm -rf "$APP_DEST"
mkdir -p "$APP_DEST/Contents/MacOS" "$APP_DEST/Contents/Resources"
cp "$BUILD_DIR/$NAME" "$APP_DEST/Contents/MacOS/$NAME"
cp "Resources/Info.plist" "$APP_DEST/Contents/Info.plist"
cp "$TMP/AppIcon.icns" "$APP_DEST/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_DEST/Contents/PkgInfo"
rm -rf "$TMP"

echo "==> Подпись (ad-hoc)"
codesign --force --deep --sign - "$APP_DEST" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP_DEST"

echo "Готово: $APP_DEST"
