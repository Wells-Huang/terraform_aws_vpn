#!/bin/bash
# 確保在 WSL (Ubuntu 等) 內執行，或在 Linux 環境下執行

WORK_DIR=$(pwd)
CERTS_DIR="$WORK_DIR/certs"

echo "建立憑證目錄: $CERTS_DIR"
mkdir -p "$CERTS_DIR"

if [ ! -d "easy-rsa" ]; then
  echo "正在下載 easy-rsa..."
  git clone https://github.com/OpenVPN/easy-rsa.git
fi

cd easy-rsa/easyrsa3

echo "初始化 PKI..."
EASYRSA_BATCH=1 ./easyrsa init-pki

echo "建立 CA..."
# 透過自動回應 Enter 來跳過 CA 的設定詢問
EASYRSA_BATCH=1 ./easyrsa build-ca nopass

echo "建立 Server 憑證..."
EASYRSA_BATCH=1 ./easyrsa build-server-full server.domain.tld nopass

echo "建立 Client 憑證..."
EASYRSA_BATCH=1 ./easyrsa build-client-full client1.domain.tld nopass

echo "複製憑證至 $CERTS_DIR..."
cp pki/ca.crt "$CERTS_DIR/"
cp pki/issued/server.domain.tld.crt "$CERTS_DIR/"
cp pki/private/server.domain.tld.key "$CERTS_DIR/"
cp pki/issued/client1.domain.tld.crt "$CERTS_DIR/"
cp pki/private/client1.domain.tld.key "$CERTS_DIR/"

echo "AWS Client VPN 的憑證已產生完畢！"
ls -lah "$CERTS_DIR"
