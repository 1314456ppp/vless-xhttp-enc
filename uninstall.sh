#!/usr/bin/env bash
# 卸载：停服务 + 删 unit + 删配置目录
set -euo pipefail
TAG="vless-xhttp"
CONF_DIR="${CONF_DIR:-/opt/vless-xhttp}"

systemctl disable --now "$TAG" 2>/dev/null || true
rm -f "/etc/systemd/system/$TAG.service"
systemctl daemon-reload
rm -rf "$CONF_DIR"
echo "已卸载 $TAG 并删除 $CONF_DIR"
