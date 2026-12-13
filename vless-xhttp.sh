#!/bin/bash
# VLESS + XHTTP + ENC + Vision 一键部署脚本
# 用法：bash <(curl -Ls https://github.com/1314456ppp/vless-xhttp-enc/raw/main/vless-xhttp.sh)

re="\033[0m"; red="\033[1;91m"; green="\e[1;32m"; yellow="\e[1;33m"; skyblue="\e[1;36m"
red() { echo -e "\033[1;91m$1\033[0m"; }
green() { echo -e "\e[1;32m$1\033[0m"; }
yellow() { echo -e "\e[1;33m$1\033[0m"; }
skyblue() { echo -e "\e[1;36m$1\033[0m"; }
reading() { read -p "$(echo -e "\033[1;91m$1")" "$2"; }

WORK_DIR="/etc/vless-xhttp"
CONF="$WORK_DIR/config.json"
CRED="$WORK_DIR/client.txt"
SERVICE="vless-xhttp"
PORT="${PORT:-10003}"
DOMAIN="${DOMAIN:-}"
XRAY_BIN=""
IS_ALPINE=0

[[ $EUID -ne 0 ]] && red "请在 root 用户下运行" && exit 1
[[ -f /etc/alpine-release ]] && IS_ALPINE=1

# ---------------- 系统与依赖 ----------------
detect_os() {
  if [[ -f /etc/alpine-release ]]; then echo "alpine"
  elif [[ -f /etc/debian_version ]]; then echo "debian"
  elif grep -qi "centos\|rocky\|almalinux\|fedora\|amazon" /etc/os-release 2>/dev/null; then echo "rhel"
  else echo "unknown"; fi
}

install_deps() {
  local os; os=$(detect_os)
  yellow "安装依赖 curl unzip openssl ..."
  case "$os" in
    alpine) apk add --no-cache bash curl unzip openssl ca-certificates >/dev/null 2>&1 ;;
    debian) apt-get update -qq >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl unzip openssl ca-certificates >/dev/null 2>&1 ;;
    rhel)   (command -v dnf >/dev/null && dnf install -y -q curl unzip openssl ca-certificates >/dev/null 2>&1) || yum install -y -q curl unzip openssl ca-certificates >/dev/null 2>&1 ;;
    *)      red "未知系统，请手动安装 curl unzip openssl"; return 1 ;;
  esac
}

find_xray() {
  local c
  for c in "$(command -v xray 2>/dev/null)" /usr/local/bin/xray /usr/bin/xray "$WORK_DIR/xray" /opt/suoha/xray; do
    [[ -n "$c" && -x "$c" ]] && { echo "$c"; return; }
  done
  c=$(find /opt /usr/local /root -maxdepth 3 -name xray -type f -perm -u+x 2>/dev/null | head -1)
  [[ -n "$c" ]] && echo "$c"
}

has_vlessenc() { "$1" help 2>&1 | grep -q vlessenc; }

install_xray() {
  XRAY_BIN="$(find_xray)"
  if [[ -n "$XRAY_BIN" ]] && has_vlessenc "$XRAY_BIN"; then
    green "已检测到 xray：$XRAY_BIN ($("$XRAY_BIN" version 2>/dev/null | head -1 | cut -d' ' -f1-2))"
    return 0
  fi
  [[ -n "$XRAY_BIN" ]] && yellow "现有 xray 不支持 vlessenc（需 >= 25.9.5），将安装新版"

  local arch url tmp
  case "$(uname -m)" in
    x86_64|amd64) arch="64" ;;
    aarch64|arm64) arch="arm64-v8a" ;;
    armv7l) arch="arm32-v7a" ;;
    *) red "不支持的架构：$(uname -m)"; return 1 ;;
  esac

  yellow "下载 Xray-core（linux-$arch）..."
  tmp=$(mktemp -d)
  for base in "https://github.com/XTLS/Xray-core/releases/latest/download" "https://ghfast.top/https://github.com/XTLS/Xray-core/releases/latest/download"; do
    url="$base/Xray-linux-$arch.zip"
    if curl -fL --connect-timeout 10 --max-time 120 -o "$tmp/x.zip" "$url" 2>/dev/null; then
      unzip -oq "$tmp/x.zip" -d "$tmp" && break
    fi
  done
  if [[ ! -f "$tmp/xray" ]]; then
    red "下载失败。手动装 Xray >= 25.9.5 后重跑，或用 XRAY_BIN=/path/to/xray 指定"
    rm -rf "$tmp"; return 1
  fi
  install -m 755 "$tmp/xray" /usr/local/bin/xray
  XRAY_BIN=/usr/local/bin/xray
  rm -rf "$tmp"
  green "已安装：$("$XRAY_BIN" version 2>/dev/null | head -1)"
}

# ---------------- 服务管理 ----------------
svc_active() {
  if [[ $IS_ALPINE -eq 1 ]]; then rc-service "$SERVICE" status 2>/dev/null | grep -q started
  else systemctl is-active --quiet "$SERVICE" 2>/dev/null; fi
}
svc_stop() {
  if [[ $IS_ALPINE -eq 1 ]]; then rc-service "$SERVICE" stop >/dev/null 2>&1; rc-update del "$SERVICE" default >/dev/null 2>&1
  else systemctl disable --now "$SERVICE" >/dev/null 2>&1; fi
}

setup_service() {
  if [[ $IS_ALPINE -eq 1 ]]; then
    cat > "/etc/init.d/$SERVICE" <<EOF
#!/sbin/openrc-run
name="$SERVICE"
command="$XRAY_BIN"
command_args="run -config $CONF"
command_background=true
pidfile="/run/$SERVICE.pid"
depend() { need net; after firewall; }
EOF
    chmod +x "/etc/init.d/$SERVICE"
    rc-update add "$SERVICE" default >/dev/null 2>&1
    rc-service "$SERVICE" restart >/dev/null 2>&1
  else
    cat > "/etc/systemd/system/$SERVICE.service" <<EOF
[Unit]
Description=VLESS XHTTP ENC Vision backend (127.0.0.1:$PORT)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$XRAY_BIN run -config $CONF
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now "$SERVICE" >/dev/null 2>&1
    systemctl restart "$SERVICE" >/dev/null 2>&1
  fi
  sleep 1
  svc_active && green "服务已启动：$SERVICE" || { red "服务启动失败"; tail -20 /var/log/messages 2>/dev/null; return 1; }
}

# ---------------- 前置反代 ----------------
port_owner() { ss -tlnp 2>/dev/null | grep -q ":$1 " && echo "used" || echo "free"; }

setup_caddy() {
  local path="$1" cert="" key=""
  command -v caddy >/dev/null 2>&1 || { red "未安装 caddy"; return 1; }
  local cfg=/etc/caddy/vless.Caddyfile
  mkdir -p /etc/caddy
  cat > "$cfg" <<EOF
$DOMAIN {
	handle $path* {
		reverse_proxy h2c://127.0.0.1:$PORT {
			flush_interval -1
		}
	}
	handle {
		respond "OK" 200
	}
}
EOF
  caddy validate --config "$cfg" --adapter caddyfile >/dev/null 2>&1 || { red "Caddyfile 校验失败"; return 1; }

  if [[ $IS_ALPINE -eq 1 ]]; then
    cat > /etc/init.d/caddy-vless <<EOF
#!/sbin/openrc-run
name="caddy-vless"
command="/usr/bin/caddy"
command_args="run --config $cfg --adapter caddyfile"
command_background=true
pidfile="/run/caddy-vless.pid"
depend() { need net; }
EOF
    chmod +x /etc/init.d/caddy-vless
    rc-update add caddy-vless default >/dev/null 2>&1
    rc-service caddy-vless restart >/dev/null 2>&1
  else
    cat > /etc/systemd/system/caddy-vless.service <<EOF
[Unit]
Description=Caddy front for $SERVICE
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$(command -v caddy) run --config $cfg --adapter caddyfile
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now caddy-vless >/dev/null 2>&1
    systemctl restart caddy-vless >/dev/null 2>&1
  fi
  green "前置已配置：Caddy 独占 443"
}

setup_nginx() {
  local path="$1" cert="$2" key="$3"
  command -v nginx >/dev/null 2>&1 || docker ps --format '{{.Names}}' 2>/dev/null | grep -q nginx || { red "未检测到 nginx"; return 1; }
  local dir=/etc/nginx/conf.d
  [[ -d /home/web/conf.d ]] && dir=/home/web/conf.d
  cat > "$dir/vless-xhttp.conf" <<EOF
server {
	listen 443 ssl;
	http2 on;
	server_name $DOMAIN;

	ssl_certificate     $cert;
	ssl_certificate_key $key;

	location $path {
		proxy_pass http://127.0.0.1:$PORT;
		proxy_http_version 2;
		proxy_set_header Host \$host;
		proxy_buffering off;
		proxy_request_buffering off;
	}

	location / {
		default_type text/plain;
		return 200 "OK";
	}
}
EOF
  if nginx -t >/dev/null 2>&1; then
    nginx -s reload >/dev/null 2>&1
  elif docker ps --format '{{.Names}}' 2>/dev/null | grep -qx nginx; then
    docker exec nginx nginx -t >/dev/null 2>&1 || { red "nginx 配置校验失败：$dir/vless-xhttp.conf"; return 1; }
    docker exec nginx nginx -s reload >/dev/null 2>&1
  else
    red "找不到可用的 nginx（宿主或容器）"; return 1
  fi
  green "前置已配置：nginx 反代（复用现有 443）"
}

# ---------------- 核心 ----------------
write_config() {
  local uuid="$1" dec="$2" path="$3"
  mkdir -p "$WORK_DIR"
  cat > "$CONF" <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "$SERVICE",
      "listen": "127.0.0.1",
      "port": $PORT,
      "protocol": "vless",
      "settings": {
        "clients": [{ "id": "$uuid", "flow": "xtls-rprx-vision" }],
        "decryption": "$dec"
      },
      "streamSettings": {
        "network": "xhttp",
        "security": "none",
        "xhttpSettings": { "path": "$path", "mode": "auto" }
      }
    }
  ],
  "outbounds": [{ "protocol": "freedom", "tag": "direct" }]
}
EOF
  "$XRAY_BIN" run -test -config "$CONF" >/dev/null 2>&1 || { red "配置校验失败"; return 1; }
}

gen_creds() {
  local uuid venc
  uuid="$("$XRAY_BIN" uuid)"
  venc="$("$XRAY_BIN" vlessenc)"
  DEC=$(printf '%s\n' "$venc" | grep -m1 '"decryption"' | sed -E 's/.*"decryption": *"([^"]+)".*/\1/')
  ENC=$(printf '%s\n' "$venc" | grep -m1 '"encryption"' | sed -E 's/.*"encryption": *"([^"]+)".*/\1/')
  [[ -n "$DEC" && -n "$ENC" ]] || { red "vlessenc 解析失败"; return 1; }
  UUID="$uuid"
  XPATH="/xhttp-$(openssl rand -hex 3 2>/dev/null || echo $RANDOM$RANDOM)"
}

print_link() {
  [[ -f "$CRED" ]] || { red "未安装，先跑安装"; return 1; }
  local uuid enc path addr port sni
  uuid=$(sed -n 1p "$CRED"); enc=$(sed -n 2p "$CRED"); path=$(sed -n 3p "$CRED")
  addr=$(sed -n 4p "$CRED"); port=$(sed -n 5p "$CRED"); sni=$(sed -n 6p "$CRED")
  [[ -z "$sni" ]] && sni="$addr"

  echo
  skyblue "================ 后端信息 ================"
  yellow "监听：127.0.0.1:$PORT   路径：$path"
  yellow "UUID：$uuid"
  skyblue "========================================="

  if [[ "$addr" == "-" ]]; then
    echo
    yellow "前置未配置，所以还没有可用的客户端链接。"
    echo "  1) 有域名且 443 空闲：DOMAIN=你的域名 bash <本脚本> install"
    echo "  2) 443 被 nginx 占：把仓库 nginx.conf 放进 conf.d，路径填 $path"
    echo "  3) 都没有：用 Caddyfile.8443 复用已有证书走非标端口"
    echo
    return 0
  fi

  echo
  skyblue "================ 客户端链接 ================"
  echo "vless://$uuid@$addr:$port?encryption=$enc&flow=xtls-rprx-vision&security=tls&sni=$sni&fp=chrome&type=xhttp&host=$sni&path=$(printf '%s' "$path" | sed 's|/|%2F|g')&mode=auto#$SERVICE"
  skyblue "==========================================="
  echo
}

do_install() {
  echo
  skyblue "===== VLESS + XHTTP + ENC + Vision 安装 ====="
  install_deps
  install_xray || return 1

  if [[ -f "$CONF" && "${FORCE:-0}" != "1" ]]; then
    green "检测到已安装，不重复生成凭据"
    if [[ -f "$CRED" && -n "${DOMAIN:-}${FRONT_HOST:-}${FRONT_PORT:-}" ]]; then
      local h p s
      h=$(sed -n 4p "$CRED"); p=$(sed -n 5p "$CRED"); s=$(sed -n 6p "$CRED")
      [[ -n "${DOMAIN:-}" ]] && { s="$DOMAIN"; [[ -z "${FRONT_HOST:-}" ]] && h="$DOMAIN"; }
      [[ -n "${FRONT_HOST:-}" ]] && h="$FRONT_HOST"
      [[ -n "${FRONT_PORT:-}" ]] && p="$FRONT_PORT"
      if [[ "$h" != "$(sed -n 4p "$CRED")" || "$p" != "$(sed -n 5p "$CRED")" || "$s" != "$(sed -n 6p "$CRED")" ]]; then
        printf '%s\n%s\n%s\n%s\n%s\n%s\n' \
          "$(sed -n 1p "$CRED")" "$(sed -n 2p "$CRED")" "$(sed -n 3p "$CRED")" "$h" "$p" "$s" > "$CRED.tmp"
        mv "$CRED.tmp" "$CRED"; chmod 600 "$CRED"
        green "已更新链接地址：$h:$p（sni=$s）"
      fi
    fi
    print_link
    yellow "要重装加 FORCE=1"
    return 0
  fi

  [[ -z "$DOMAIN" && -t 0 ]] && reading "输入已解析到本机的域名（可留空，稍后手工配前置）：" DOMAIN
  gen_creds || return 1
  write_config "$UUID" "$DEC" "$XPATH" || return 1
  setup_service || return 1

  local front_host="-" front_port="-"
  if [[ -n "$DOMAIN" ]]; then
    if [[ "$(port_owner 443)" == "free" ]] && command -v caddy >/dev/null 2>&1 && [[ -z "${FRONT_PORT:-}" ]]; then
      setup_caddy "$XPATH" && { front_host="$DOMAIN"; front_port=443; }
    else
      yellow "前置需手工接（见仓库 README：Caddyfile / nginx.conf / Caddyfile.8443）"
      front_host="$DOMAIN"; front_port="${FRONT_PORT:-443}"
    fi
  else
    yellow "未给域名，只装后端。稍后用 DOMAIN=你的域名 重跑即可接 443"
  fi
  # 手工配了非标端口前置时，用 FRONT_HOST / FRONT_PORT 覆盖链接里的地址
  [[ -n "${FRONT_HOST:-}" ]] && front_host="$FRONT_HOST"
  [[ -n "${FRONT_PORT:-}" ]] && front_port="$FRONT_PORT"
  # sni 用域名（证书 CN），地址可以是 IP
  local front_sni="$front_host"
  [[ -n "$DOMAIN" ]] && front_sni="$DOMAIN"
  printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$UUID" "$ENC" "$XPATH" "$front_host" "$front_port" "$front_sni" > "$CRED"
  chmod 600 "$CRED"

  print_link
  green "安装完成。服务名：$SERVICE（重看链接：bash <本脚本> info）"
}

remove_front() {
  local removed=0 f
  [[ -f /etc/caddy/vless.Caddyfile ]] && { rm -f /etc/caddy/vless.Caddyfile; removed=1; }
  if [[ $IS_ALPINE -eq 1 ]]; then
    if [[ -f /etc/init.d/caddy-vless ]]; then
      rc-service caddy-vless stop >/dev/null 2>&1
      rc-update del caddy-vless default >/dev/null 2>&1
      rm -f /etc/init.d/caddy-vless; removed=1
    fi
  else
    if [[ -f /etc/systemd/system/caddy-vless.service ]]; then
      systemctl disable --now caddy-vless >/dev/null 2>&1
      rm -f /etc/systemd/system/caddy-vless.service
      systemctl daemon-reload
      removed=1
    fi
  fi
  for f in /etc/nginx/conf.d/vless-xhttp.conf /home/web/conf.d/vless-xhttp.conf; do
    if [[ -f "$f" ]]; then
      rm -f "$f"; removed=1
      if nginx -t >/dev/null 2>&1; then
        nginx -s reload >/dev/null 2>&1
      elif docker ps --format '{{.Names}}' 2>/dev/null | grep -qx nginx; then
        docker exec nginx nginx -s reload >/dev/null 2>&1
      fi
    fi
  done
  [[ $removed -eq 1 ]] && green "前置片段已清理" || yellow "未发现前置片段"
}

do_uninstall() {
  local purge="${1:-0}" has_install=0 has_xray=0
  [[ -f "$CONF" || -d "$WORK_DIR" ]] && has_install=1
  [[ -f /usr/local/bin/xray ]] && has_xray=1

  if [[ $has_install -eq 0 && ( "$purge" != "1" || $has_xray -eq 0 ) ]]; then
    yellow "未检测到安装，无需卸载"; return 0
  fi

  echo
  yellow "将删除："
  [[ $has_install -eq 1 ]] && {
    echo "  · 服务 $SERVICE（$([[ $IS_ALPINE -eq 1 ]] && echo openrc || echo systemd)）"
    echo "  · 配置目录 $WORK_DIR（含凭据，删了不可恢复）"
    echo "  · 前置片段（Caddy / nginx，存在才删）"
  }
  [[ "$purge" == "1" && $has_xray -eq 1 ]] && echo "  · Xray 二进制 /usr/local/bin/xray"
  echo
  if [[ "${YES:-0}" != "1" ]]; then
    if [[ -t 0 ]]; then
      local c; reading "确认删除？输入 y 继续（其他任意键取消）：" c
      [[ "$c" != "y" && "$c" != "Y" ]] && { yellow "已取消，什么都没动"; return 0; }
    else
      red "非交互环境不会自动删，确认请加 YES=1"
      yellow "例如：YES=1 bash vless-xhttp.sh uninstall"
      return 1
    fi
  fi

  if [[ $has_install -eq 1 ]]; then
    yellow "卸载 $SERVICE ..."
    svc_stop
    if [[ $IS_ALPINE -eq 1 ]]; then rm -f "/etc/init.d/$SERVICE"
    else rm -f "/etc/systemd/system/$SERVICE.service"; systemctl daemon-reload; fi
    rm -rf "$WORK_DIR"
    remove_front
  fi

  if [[ "$purge" == "1" ]]; then
    if [[ $has_xray -eq 1 ]]; then
      rm -f /usr/local/bin/xray && green "已删除 /usr/local/bin/xray"
    else
      yellow "未发现 /usr/local/bin/xray，跳过"
    fi
  fi

  echo
  green "卸载完成，未留备份。"
  [[ $has_install -eq 1 ]] && yellow "客户端里那条 vless:// 链接记得自己删掉。"
}

do_status() {
  if [[ -f "$CONF" ]]; then
    svc_active && green "服务运行中" || red "服务未运行"
    ss -tlnp 2>/dev/null | grep ":$PORT " || yellow "端口 $PORT 未监听"
    [[ -f "$CRED" ]] && print_link
  else
    yellow "未安装"
  fi
}

menu() {
  echo
  skyblue "  VLESS + XHTTP + ENC + Vision 管理脚本"
  echo "  1. 安装"
  echo "  2. 查看链接"
  echo "  3. 状态"
  echo "  4. 卸载（保留 Xray）"
  echo "  5. 彻底卸载（连 Xray 一起删）"
  echo "  0. 退出"
  echo
  local c; reading "请选择 [0-5]：" c
  case "$c" in
    1) do_install ;;
    2) print_link ;;
    3) do_status ;;
    4) do_uninstall 0 ;;
    5) do_uninstall 1 ;;
    0) exit 0 ;;
    *) red "无效选择" ;;
  esac
}

case "${1:-}" in
  install)   do_install ;;
  info)      print_link ;;
  status)    do_status ;;
  uninstall) do_uninstall 0 ;;
  purge)     do_uninstall 1 ;;
  "")        [[ -t 0 ]] && menu || do_install ;;
  *)         red "未知参数：$1（可用：install | info | status | uninstall | purge）"; exit 1 ;;
esac
