# vless-xhttp-enc

VLESS + XHTTP + ENC + Vision 一键部署。前置反代终止 TLS，后端只监听 `127.0.0.1`。

```
客户端 --TLS:443--> Caddy/nginx --h2c--> Xray 127.0.0.1:10003
```

ENC（VLESS Encryption）在 XHTTP 里，前置解了 TLS 也看不到 VLESS 内容。Vision 只有配合 ENC 才能在 XHTTP 上开，裸 XHTTP+TLS 开不了。

## 支持系统列表：

Debian Ubuntu CentOS Alpine Fedora Alma-linux Rocky-linux Amazon-linux

```bash
bash <(curl -Ls https://github.com/1314456ppp/vless-xhttp-enc/raw/main/vless-xhttp.sh)
```

`raw` 域名国内不通时用镜像：

```bash
bash <(curl -Ls https://cdn.jsdelivr.net/gh/1314456ppp/vless-xhttp-enc@main/vless-xhttp.sh)
```

## 脚本菜单

| 选项 | 说明 |
|---|---|
| 1. 安装 | 装依赖 → 下载 Xray → 生成 UUID/密钥 → 起服务 → 出链接 |
| 2. 查看链接 | 重印客户端链接，不换凭据 |
| 3. 状态 | 服务状态 + 端口监听 |
| 4. 卸载 | 停服务、删配置目录、清前置片段（**保留 Xray**） |
| 5. 彻底卸载 | 上面全部 + 删 `/usr/local/bin/xray` |

也可以直接带参数跑，适合非交互环境：

```bash
bash vless-xhttp.sh install     # 安装（幂等，已装则只重印链接）
bash vless-xhttp.sh info        # 查看链接
bash vless-xhttp.sh status      # 状态
bash vless-xhttp.sh uninstall   # 卸载，保留 Xray
bash vless-xhttp.sh purge       # 彻底卸载，连 Xray 一起删
```

卸载会二次确认，输入 `y` 才动手。非交互环境（`curl | bash`、脚本调用）默认拒绝删除，必须显式加 `YES=1`：

```bash
YES=1 bash vless-xhttp.sh uninstall
```

删掉的东西：服务、`/etc/vless-xhttp`、`/etc/caddy/vless.Caddyfile` + `caddy-vless` 服务、`conf.d/vless-xhttp.conf`（有才删）。**不留备份。**

带域名安装时，如果 443 空闲且已装 Caddy，会自动把前置接上并签证书：

```bash
DOMAIN=example.com bash vless-xhttp.sh install
```

## 环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `DOMAIN` | 空 | 域名。留空只装后端，前置手工接 |
| `PORT` | 10003 | 后端端口，只绑 127.0.0.1 |
| `XHTTP_PATH` | `/xhttp-<随机>` | XHTTP 路径 |
| `FRONT_HOST` | 同 DOMAIN | 链接里的连接地址。IP 直连时填 IP |
| `FRONT_PORT` | 443 | 链接里的端口 |
| `FORCE` | 0 | 1 = 重新生成凭据 |

凭据存在 `/etc/vless-xhttp/client.txt`，重跑不会换。

非标端口 + IP 直连的写法（前置用 `Caddyfile.8443` 时）：

```bash
DOMAIN=old.example.com FRONT_HOST=1.2.3.4 FRONT_PORT=8443 bash vless-xhttp.sh install
```

出来的是 `vless://UUID@1.2.3.4:8443?...&sni=old.example.com&host=old.example.com` —— 地址走 IP，sni 走证书域名。

## 前置（443 被占用时）

| 文件 | 场景 |
|---|---|
| `Caddyfile` | Caddy 独占 443，最简单 |
| `nginx.conf` | 443 已被 nginx 占，加个 server block（nginx >= 1.25.1） |
| `Caddyfile.8443` | 443 被占且暂时没有 DNS 记录，复用已有证书走非标端口 |

`Caddyfile.8443` 的原理：把手上一张有效证书绑到 8443，客户端用 **IP 直连 + sni 指向证书域名**。证书域名不需要解析 —— TLS 校验只比对 sni 和证书 CN，不查 DNS。

## 客户端

需要支持 ENC + Vision + XHTTP 的新内核（Xray 25.9.5+ / mihomo 新版）。老内核导入会丢掉 `encryption` 字段，表现为握手失败。

Xray 26 起 `allowInsecure` 已移除，自签证书调试要用 `pinnedPeerCertSha256`，所以正式环境必须用可信证书。

链接里的 `encryption` 值是 base64url 字符集（`A-Za-z0-9-_`），在 query 里天然安全，不需要再做 URL 编码。

## 排错

- `xhttp` 路径返回 404 是正常的 —— Xray 对非 XHTTP 请求统一回 404，正好当伪装。
- 前置到后端必须 h2c（HTTP/2 明文）。Caddy 用 `h2c://`，nginx 用 `proxy_http_version 2`（>= 1.25.1）。
- Caddy 只写 `:8443` 不会启 TLS，必须写 `https://域名:8443`。
- 后端日志：`journalctl -u vless-xhttp -f`
