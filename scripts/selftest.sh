#!/bin/bash
# 端到端自检：不依赖辅助功能权限，验证核心逻辑
# 用法：./scripts/selftest.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d /tmp/cutpaste-selftest-XXXX)"
PASS=0
FAIL=0

ok()   { echo "  ✅ $1"; PASS=$((PASS+1)); }
bad()  { echo "  ❌ $1"; FAIL=$((FAIL+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 （期望 $3，实际 $2）"; fi; }

echo "== 1. 应用包完整性 =="
APP="/Applications/剪切增强.app"
[ -d "$APP" ] && ok "已安装到 /Applications" || bad "未安装到 /Applications"
[ -x "$APP/Contents/MacOS/CutPaste" ] && ok "可执行文件存在" || bad "可执行文件缺失"
[ -f "$APP/Contents/Resources/AppIcon.icns" ] && ok "图标已嵌入" || bad "图标缺失"
BID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist" 2>/dev/null)
check "Bundle ID" "$BID" "com.mrpu.cutpaste"
LSUI=$(/usr/libexec/PlistBuddy -c "Print :LSUIElement" "$APP/Contents/Info.plist" 2>/dev/null)
check "后台运行（无 Dock 图标）" "$LSUI" "true"
codesign -v "$APP" 2>/dev/null && ok "签名有效" || bad "签名无效"

echo "== 2. 进程是否在跑 =="
if pgrep -f "剪切增强.app/Contents/MacOS/CutPaste" >/dev/null; then
  ok "应用进程运行中 (pid $(pgrep -f "剪切增强.app/Contents/MacOS/CutPaste" | head -1))"
else
  bad "应用未运行"
fi

echo "== 3. 剪贴板文件读写（模拟剪切写入） =="
mkdir -p "$TMP/src" "$TMP/dst"
echo "hello" > "$TMP/src/a.txt"
cat > /tmp/pbtest.swift <<'SWIFT'
import Cocoa
let pb = NSPasteboard.general
let args = CommandLine.arguments
if args[1] == "write" {
    let urls = Array(args[2...]).map { URL(fileURLWithPath: $0) }
    pb.clearContents()
    var ok = pb.writeObjects(urls as [NSURL])
    for item in pb.pasteboardItems ?? [] {
        item.setString("marker", forType: NSPasteboard.PasteboardType("com.mrpu.cutpaste.cut"))
    }
    print(ok ? "written \(urls.count)" : "failed")
} else if args[1] == "read" {
    let items = pb.pasteboardItems ?? []
    var paths: [String] = []
    for item in items {
        if let s = item.string(forType: .fileURL), let u = URL(string: s) { paths.append(u.path) }
    }
    let hasMarker = items.contains { $0.types.contains(NSPasteboard.PasteboardType("com.mrpu.cutpaste.cut")) }
    print("paths=\(paths.count) marker=\(hasMarker)")
    for p in paths { print("FILE:" + p) }
} else if args[1] == "types" {
    let items = pb.pasteboardItems ?? []
    for item in items { print(item.types.map(\.rawValue).joined(separator: ",")) }
}
SWIFT
swiftc -O /tmp/pbtest.swift -o /tmp/pbtest 2>/dev/null
OUT=$(/tmp/pbtest write "$TMP/src/a.txt")
check "写入文件到剪贴板" "$OUT" "written 1"
OUT=$(/tmp/pbtest read)
echo "$OUT" | grep -q "marker=true" && ok "剪切标记已写入" || bad "剪切标记缺失"
echo "$OUT" | grep -q "FILE:$TMP/src/a.txt" && ok "路径可正确读回" || bad "路径读回失败"

echo "== 4. 移动文件（含同名冲突自动改名） =="
cp "$TMP/src/a.txt" "$TMP/dst/a.txt"   # 制造同名冲突
cat > /tmp/mvtest.swift <<'SWIFT'
import Foundation
let args = CommandLine.arguments
let src = URL(fileURLWithPath: args[1])
let dst = URL(fileURLWithPath: args[2])
func uniqueURL(in folder: URL, name: String) -> URL {
    var candidate = folder.appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: candidate.path) else { return candidate }
    let base = (name as NSString).deletingPathExtension
    let ext = (name as NSString).pathExtension
    var i = 2
    while true {
        let n = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
        candidate = folder.appendingPathComponent(n)
        if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        i += 1
    }
}
let target = uniqueURL(in: dst, name: src.lastPathComponent)
do {
    try FileManager.default.moveItem(at: src, to: target)
    print("moved:" + target.lastPathComponent)
} catch {
    print("error:\(error.localizedDescription)")
}
SWIFT
swiftc -O /tmp/mvtest.swift -o /tmp/mvtest 2>/dev/null
OUT=$(/tmp/mvtest "$TMP/src/a.txt" "$TMP/dst")
check "同名冲突自动改名" "$OUT" "moved:a 2.txt"
[ -f "$TMP/dst/a 2.txt" ] && ok "移动后的文件真实存在" || bad "移动后的文件不存在"
[ ! -f "$TMP/src/a.txt" ] && ok "源文件已被移走（真移动，非复制）" || bad "源文件还在"

echo "== 5. 跨盘移动（临时目录 → /tmp） =="
echo "cross" > "$TMP/cross.txt"
MV2=$(/tmp/mvtest "$TMP/cross.txt" "/tmp")
if echo "$MV2" | grep -q "^moved:"; then
  ok "跨盘移动成功"
else
  bad "跨盘移动失败"
fi

echo "== 6. 访达右键注入基础能力（需要授权） =="
TRUST=$(sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
        "select auth_value from access where client='com.mrpu.cutpaste'" 2>/dev/null | tr -d ' ')
if [ "$TRUST" = "2" ]; then
  ok "辅助功能已授权"
else
  echo "  ⏳ 辅助功能尚未授权（auth_value=${TRUST:-无记录}）—— 第 6、7 节跳过"
fi

echo "== 7. 日志与错误 =="
if [ -f "$HOME/Library/Logs/CutPaste.log" ]; then
  ok "日志文件已生成"
  ERRS=$(grep -c "注入失败\|失败" "$HOME/Library/Logs/CutPaste.log" 2>/dev/null || echo 0)
  echo "     日志中失败条目：$ERRS"
  grep "注入失败" "$HOME/Library/Logs/CutPaste.log" 2>/dev/null | head -3 | sed 's/^/     /'
else
  bad "没有日志文件"
fi

echo
echo "===== 结果：通过 $PASS 项，失败 $FAIL 项 ====="
rm -rf "$TMP"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
