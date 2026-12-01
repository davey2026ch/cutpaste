#!/bin/bash
# 一键安装：把 app 装到「应用程序」，并注册访达右键「剪切」
# 用法：./scripts/install.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="剪切增强"
SRC="$ROOT/build/$APP_NAME.app"
DEST="/Applications/$APP_NAME.app"
SERVICE_SRC="$ROOT/Resources/剪切.workflow"
SERVICE_DEST="$HOME/Library/Services/剪切.workflow"

if [ ! -d "$SRC" ]; then
  echo "❌ 找不到 $SRC，请先运行 ./scripts/build.sh --sign"
  exit 1
fi

echo "==> 关闭正在运行的旧版本"
pkill -f "$APP_NAME.app/Contents/MacOS/CutPaste" 2>/dev/null || true
sleep 0.6

echo "==> 安装应用到 /Applications"
rm -rf "$DEST"
cp -R "$SRC" "$DEST"
codesign --verify --deep --strict "$DEST" && echo "    签名校验通过"

echo "==> 注册访达右键「剪切」（快速操作）"
mkdir -p "$HOME/Library/Services"
rm -rf "$SERVICE_DEST"
cp -R "$SERVICE_SRC" "$SERVICE_DEST"
echo "    已安装到 $SERVICE_DEST"

echo "==> 刷新系统服务列表"
killall Finder 2>/dev/null || true
sleep 2
/System/Library/CoreServices/pbs -update 2>/dev/null || true

echo "==> 启动应用"
rm -rf "$HOME/Library/Application Support/CutPaste/inbox"
open "$DEST"
sleep 2

echo
echo "===== 安装完成 ====="
echo "应用：$DEST"
echo "右键菜单：访达里右键文件 → 剪切"
echo
echo "第一次使用请确认：系统设置 → 隐私与安全性 → 辅助功能 → 剪切增强 已勾选"
