#!/usr/bin/env bash
# VLESS + XHTTP + ENC + Vision 一键部署（后端只监听 127.0.0.1）
# 首次：DOMAIN=example.com ./install.sh
# 重跑：直接 ./install.sh 只重新打印链接，不会换凭据
# 重装：FORCE=1 ./install.sh（会重新生成 UUID 和密钥）
set -euo pipefail

PORT="${PORT:-10003}"
CONF_DIR="${CONF_DIR:-/opt/vless-xhttp}"
DOMAIN="${DOMAIN:-}"
XHTTP_PATH="${XHTTP_PATH:-/xhttp-$(openssl rand -hex 3)}"
TAG="vless-xhttp"
CRED="$CONF_DIR/client.txt"

[[ $EUID -eq 0 ]] || { echo "错误：需要 root 运行" >&2; exit 1; }

find_xray() {
  [[ -n "${XRAY_BIN:-}" && -x "${XRAY_BIN:-}" ]] && { echo "$XRAY_BIN"; return; }
  local c
  c=$(command -v xray 2>/dev/null || true)
  [[ -n "$c" ]] && { echo "$c"; return; }
  for p in /usr/local/bin/xray /usr/bin/xray /opt/xray/xray /usr/local/xray/xray; do
    [[ -x "$p" ]] && { echo "$p"; return; }
  done
  find /opt /usr/local /root -maxdepth 3 -name xray -type f -perm -u+x 2>/dev/null | head -1
}
XRAY_BIN="$(find_xray)"
[[ -n "$XRAY_BIN" ]] || { echo "错误：找不到 xray，用 XRAY_BIN=/path/to/xray 指定" >&2; exit 1; }

print_link() {
  local uuid enc path
  uuid=$(sed -n '1p' "$CRED"); enc=$(sed -n '2p' "$CRED"); path=$(sed -n '3p' "$CRED")
  echo
  echo "后端：127.0.0.1:$PORT   路径：$path   UUID：$uuid"
  echo
  if [[ -n "$DOMAIN" ]]; then
    echo "客户端链接（前置需把 $DOMAIN 反代到 127.0.0.1:$PORT）："
    echo "vless://$uuid@$DOMAIN:443?encryption=$enc&flow=xtls-rprx-vision&security=tls&sni=$DOMAIN&fp=chrome&type=xhttp&host=$DOMAIN&path=$(printf '%s' "$path" | sed 's|/|%2F|g')&mode=auto#$TAG"
  else
    echo "未给 DOMAIN。补上域名重跑即可打印链接："
    echo "  DOMAIN=example.com $0"
  fi
  echo
}

# ---------- 已部署：只重印链接 ----------
if [[ -f "$CONF_DIR/config.json" && "${FORCE:-0}" != "1" ]]; then
  [[ -f "$CRED" ]] || { echo "错误：$CRED 缺失，凭据无法恢复。重装请加 FORCE=1" >&2; exit 1; }
  echo "检测到已部署，不重复生成凭据。"
  print_link
  exit 0
fi

# ---------- 1. 生成凭据 ----------
UUID="$("$XRAY_BIN" uuid)"
VENC="$("$XRAY_BIN" vlessenc)"
DEC=$(printf '%s\n' "$VENC" | grep -m1 '"decryption"' | sed -E 's/.*"decryption": *"([^"]+)".*/\1/')
ENC=$(printf '%s\n' "$VENC" | grep -m1 '"encryption"' | sed -E 's/.*"encryption": *"([^"]+)".*/\1/')
[[ -n "$DEC" && -n "$ENC" ]] || { echo "错误：vlessenc 输出解析失败（xray 需 >= 25.9.5）" >&2; exit 1; }

# ---------- 2. 写配置 ----------
mkdir -p "$CONF_DIR"
cat > "$CONF_DIR/config.json" <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "$TAG",
      "listen": "127.0.0.1",
      "port": $PORT,
      "protocol": "vless",
      "settings": {
        "clients": [{ "id": "$UUID", "flow": "xtls-rprx-vision" }],
        "decryption": "$DEC"
      },
      "streamSettings": {
        "network": "xhttp",
        "security": "none",
        "xhttpSettings": { "path": "$XHTTP_PATH", "mode": "auto" }
      }
    }
  ],
  "outbounds": [{ "protocol": "freedom", "tag": "direct" }]
}
EOF
printf '%s\n%s\n%s\n' "$UUID" "$ENC" "$XHTTP_PATH" > "$CRED"
chmod 600 "$CRED"

"$XRAY_BIN" run -test -config "$CONF_DIR/config.json" >/dev/null 2>&1 \
  || { echo "错误：配置校验失败。手动看：$XRAY_BIN run -test -config $CONF_DIR/config.json" >&2; exit 1; }

# ---------- 3. 起服务 ----------
cat > /etc/systemd/system/$TAG.service <<EOF
[Unit]
Description=VLESS XHTTP ENC Vision backend (127.0.0.1:$PORT)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$XRAY_BIN run -config $CONF_DIR/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now "$TAG" >/dev/null 2>&1
sleep 1
systemctl is-active --quiet "$TAG" || { echo "错误：服务没起来，看 journalctl -u $TAG -n 30" >&2; exit 1; }

print_link
