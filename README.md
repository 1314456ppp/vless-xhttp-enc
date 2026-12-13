# vless-xhttp-enc

VLESS + XHTTP + ENC + Vision，前置反代终止 TLS，后端只听 `127.0.0.1`。

```
客户端 --TLS:443--> Caddy/nginx --h2c--> Xray 127.0.0.1:10003
```

ENC（VLESS Encryption）在 XHTTP 里，前置解了 TLS 也看不到 VLESS 内容。Vision 只有配合 ENC 才能在 XHTTP 上开，裸 XHTTP+TLS 开不了。

## 部署

前提：Xray >= 25.9.5（要有 `vlessenc` 子命令）、有域名、443 能对外。

```bash
# 1. 后端（自动生成 UUID + 密钥，起 systemd 服务）
DOMAIN=example.com ./install.sh

# 2. 前置二选一
#    A. Caddy 独占 443：把 Caddyfile 合并进 /etc/caddy/Caddyfile，caddy reload
#    B. 443 已被 nginx 占：把 nginx.conf 放进 conf.d，nginx -t && nginx -s reload

# 3. 脚本会直接打印客户端链接，导入即可
```

重跑 `./install.sh` 只重印链接，不会换凭据（凭据存在 `/opt/vless-xhttp/client.txt`）。要重装加 `FORCE=1`。

卸载：`./uninstall.sh`

## 环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `DOMAIN` | 空 | 用于生成客户端链接 |
| `PORT` | 10003 | 后端端口，只绑 127.0.0.1 |
| `XHTTP_PATH` | `/xhttp-<随机>` | XHTTP 路径，前置和客户端必须一致 |
| `XRAY_BIN` | 自动探测 | xray 可执行文件路径 |
| `FORCE` | 0 | 1 = 重新生成凭据 |

## 客户端

需要支持 ENC + Vision + XHTTP 的新内核（Xray 系 25.9.5+ / mihomo 新版）。老客户端导入会丢掉 `encryption` 字段，表现为握手失败。

Xray 26 起 `allowInsecure` 已移除，自签证书调试要用 `pinnedPeerCertSha256`，所以正式环境必须用可信证书。

## 排错

- `xhttp` 路径返回 404 是正常的 —— Xray 对非 XHTTP 请求统一回 404，正好当伪装。
- 前置到后端必须 h2c（HTTP/2 明文）。Caddy 用 `h2c://`，nginx 用 `proxy_http_version 2`（>= 1.25.1）。
- 后端日志：`journalctl -u vless-xhttp -f`
