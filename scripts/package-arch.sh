#!/bin/bash
# 分别产出 arm64（Apple 芯片）和 x86_64（Intel）两个独立安装包
# 用法：./scripts/package-arch.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="剪切增强"
VERSION="1.0.0"
BUILD="$ROOT/build"
DIST="$ROOT/dist"

rm -rf "$DIST"
mkdir -p "$DIST"

build_and_pack() {
  local arch="$1"       # arm64 / x86_64
  local label="$2"      # AppleSilicon / Intel
  local archname="$3"   # 在文件名里显示的架构名

  echo "======== 构建 $label ($arch) ========"
  "$ROOT/scripts/build.sh" --sign --arch "$arch" >/dev/null

  local APP="$BUILD/$APP_NAME.app"
  lipo -archs "$APP/Contents/MacOS/CutPaste" | sed 's/^/  架构校验: /'

  local DMG="$DIST/${APP_NAME}-${VERSION}-${archname}.dmg"
  local ZIP="$DIST/${APP_NAME}-${VERSION}-${archname}.zip"

  echo "  打包 zip"
  # 用 ditto 保留签名与权限；去掉 __MACOSX 冗余
  ditto -c -k --norsrc --keepParent "$APP" "$ZIP"

  echo "  制作 dmg"
  local STAGE="$BUILD/dmg-stage-$arch"
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/应用程序"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO -quiet "$DMG"
  rm -rf "$STAGE"

  codesign --verify --deep --strict "$APP" && echo "  签名校验通过"
  printf "  %-46s %s\n" "$(basename "$DMG")" "$(du -h "$DMG" | cut -f1)"
  printf "  %-46s %s\n" "$(basename "$ZIP")" "$(du -h "$ZIP" | cut -f1)"
}

build_and_pack arm64  AppleSilicon  AppleSilicon
build_and_pack x86_64 Intel         Intel

echo
echo "===== 产物 ====="
ls -lh "$DIST"
