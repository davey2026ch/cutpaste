#!/bin/bash
# 打包成可分发产物：.app + .zip + .dmg
# 用法：./scripts/package.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="剪切增强"
VERSION="1.0.0"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP="$BUILD/$APP_NAME.app"

if [ ! -d "$APP" ]; then
  echo "❌ 找不到 $APP，请先运行 ./scripts/build.sh --sign"
  exit 1
fi

rm -rf "$DIST"
mkdir -p "$DIST"

ZIP="$DIST/${APP_NAME}-${VERSION}.zip"
DMG="$DIST/${APP_NAME}-${VERSION}.dmg"

echo "==> 打包 zip（保留权限与签名）"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

echo "==> 制作 dmg"
STAGE="$BUILD/dmg-stage"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/应用程序"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO -quiet "$DMG"
rm -rf "$STAGE"

echo "==> 校验"
codesign --verify --deep --strict "$APP" && echo "    签名校验通过"
for f in "$ZIP" "$DMG"; do
  printf "    %-40s %s\n" "$(basename "$f")" "$(du -h "$f" | cut -f1)"
done

echo
echo "===== 产物位于 $DIST ====="
ls -1 "$DIST"
