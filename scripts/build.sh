#!/bin/bash
# 打包成 .app —— 用法：./scripts/build.sh [--sign]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="剪切增强"
BUNDLE_ID="com.mrpu.cutpaste"
VERSION="1.0.0"
BUILD="$ROOT/build"
APP="$BUILD/$APP_NAME.app"
BIN_NAME="CutPaste"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 支持的架构：arm64（Apple 芯片）+ x86_64（Intel）
# 用法：
#   ./scripts/build.sh --sign            编译当前机器架构（默认 arm64 或本机）
#   ./scripts/build.sh --sign --arch all 同时编译两个架构并合并成通用二进制
ARCH="native"
SIGN=0
for arg in "$@"; do
  case "$arg" in
    --sign) SIGN=1 ;;
    --arch) shift ;;
    all) ARCH="all" ;;
    arm64) ARCH="arm64" ;;
    x86_64) ARCH="x86_64" ;;
  esac
done
# 重新解析 --arch 的值
prev=""
for arg in "$@"; do
  if [ "$prev" = "--arch" ]; then ARCH="$arg"; fi
  prev="$arg"
done

SRC=("$ROOT"/Sources/CutPaste/*.swift)
BIN="$APP/Contents/MacOS/$BIN_NAME"

build_arch() {
  local arch="$1"
  local out="$2"
  echo "==> 编译 $arch"
  swiftc -swift-version 5 -O \
    -target "$arch-apple-macos13.0" \
    -o "$out" "${SRC[@]}"
}

case "$ARCH" in
  all)
    TMP1="$(mktemp -d)/CutPaste-arm64"
    TMP2="$(mktemp -d)/CutPaste-x86_64"
    build_arch arm64 "$TMP1"
    build_arch x86_64 "$TMP2"
    echo "==> 合并为通用二进制"
    lipo -create -output "$BIN" "$TMP1" "$TMP2"
    lipo -archs "$BIN" | sed 's/^/    架构: /'
    ;;
  arm64|x86_64)
    build_arch "$ARCH" "$BIN"
    ;;
  *)
    case "$(uname -m)" in
      arm64) build_arch arm64 "$BIN" ;;
      *) build_arch x86_64 "$BIN" ;;
    esac
    ;;
esac

echo "==> 写 Info.plist"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$BIN_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>剪切增强需要控制访达，用于在右键菜单中加入「剪切」以及读取当前打开的文件夹位置。</string>
    <key>NSHumanReadableCopyright</key><string>剪切增强 · 用 ⌘X 在访达里剪切文件</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key><string>剪切</string>
            </dict>
            <key>NSMessage</key><string>cutFromFinder</string>
            <key>NSPortName</key><string>CutPasteService</string>
            <key>NSRequiredContext</key>
            <dict>
                <key>NSApplicationIdentifier</key><string>com.apple.finder</string>
            </dict>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
                <string>public.folder</string>
                <string>public.directory</string>
                <string>public.data</string>
                <string>com.apple.package</string>
            </array>
            <key>NSReturnTypes</key><array/>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "==> 生成图标"
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
SWIFT_ICON="$ROOT/scripts/make_icon.swift"
if [ -f "$SWIFT_ICON" ]; then
  set +e
  swiftc -O "$SWIFT_ICON" -o "$BUILD/make_icon" 2>&1 | grep -E "error" | head -5
  [ -x "$BUILD/make_icon" ] && "$BUILD/make_icon" "$ICONSET"
  set -e
fi
if [ -f "$ICONSET/icon_512x512@2x.png" ]; then
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null
  echo "    图标已嵌入"
fi

echo "==> 签名"
if [ "${1:-}" = "--sign" ] && security find-identity -v -p codesigning 2>/dev/null | grep -q "CutPaste Local"; then
  codesign --force --deep --sign "CutPaste Local" --identifier "$BUNDLE_ID" "$APP"
  echo "    已用 CutPaste Local 签名"
else
  codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP" 2>/dev/null || true
  echo "    已临时签名（ad-hoc）"
fi

echo "==> 完成：$APP"
du -sh "$APP"
