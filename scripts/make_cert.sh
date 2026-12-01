#!/bin/bash
# 创建固定的本地自签证书，用于给应用签名。
# 为什么需要：macOS 的「辅助功能」授权是绑定到「签名身份」的。
# 用 ad-hoc（--sign -）时，每次重新打包签名都变，系统就认为是个陌生程序 → 又要你重新授权。
# 用固定证书签名后，更新版本时授权会一直保留。
set -euo pipefail

CERT_NAME="CutPaste Local"
KEYCHAIN="$HOME/Library/Keychains/cutpaste-signing.keychain-db"
PASS="cutpaste-local"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
  echo "✅ 证书「$CERT_NAME」已存在，无需重建"
  security find-identity -v -p codesigning | grep "$CERT_NAME"
  exit 0
fi

echo "==> 创建签名专用钥匙串"
security delete-keychain "$KEYCHAIN" 2>/dev/null || true
security create-keychain -p "$PASS" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASS" "$KEYCHAIN"
security list-keychains -d user -s $(security list-keychains -d user | sed 's/"//g') "$KEYCHAIN"

TMP="$(mktemp -d)"
cat > "$TMP/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $CERT_NAME
O = CutPaste Local Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF

echo "==> 生成自签证书"
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -days 3650 -config "$TMP/cert.conf" >/dev/null 2>&1

openssl pkcs12 -export -legacy \
  -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/identity.p12" -passout pass:"$PASS" >/dev/null 2>&1 \
  || openssl pkcs12 -export \
      -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
      -out "$TMP/identity.p12" -passout pass:"$PASS" >/dev/null 2>&1

echo "==> 导入钥匙串"
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$PASS" \
  -T /usr/bin/codesign -T /usr/bin/security >/dev/null

# 让 codesign 调用时不再弹窗询问
security set-key-partition-list -S apple-tool:,apple:,codesign: \
  -s -k "$PASS" "$KEYCHAIN" >/dev/null 2>&1 || true

# 信任这张证书（签名校验需要）
echo "==> 设为可信（如果你看到系统密码框，输入一次即可）"
security add-trusted-cert -d -r trustRoot -k "$KEYCHAIN" "$TMP/cert.pem" 2>/dev/null \
  || security add-trusted-cert -r trustRoot -k "$KEYCHAIN" "$TMP/cert.pem" 2>/dev/null \
  || echo "   （跳过信任步骤，签名仍然可用，只是校验时会提示）"

rm -rf "$TMP"

echo "==> 验证"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
  echo "✅ 证书创建成功："
  security find-identity -v -p codesigning | grep "$CERT_NAME"
else
  echo "❌ 证书创建失败"
  exit 1
fi
