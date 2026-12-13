# vless-xhttp-enc

VLESS + XHTTP + ENC + Vision，前置反代终止 TLS，后端只听 `127.0.0.1`。

```
客户端 --TLS:443--> Caddy/nginx --h2c--> Xray 127.0.0.1:10003
```

ENC（VLESS Encryption）在 XHTTP 里，前置解了 TLS 也看不到 VLESS 内容。Vision 只有配合 ENC 才能在 XHTTP 上开，裸 XHTTP+TLS 开不了。

## 一键安装

不用 clone，直接跑（root）：

```bash
# 后端：自动生成 UUID + 密钥 + systemd 服务，并打印客户端链接
DOMAIN=example.com bash -c "$(curl -fsSL https://cdn.jsdelivr.net/gh/1314456ppp/vless-xhttp-enc@main/install.sh)"
```

`raw.githubusercontent.com` 国内直连不通，上面的 jsdelivr 是镜像。要 clone 也行：

```bash
git clone https://github.com/1314456ppp/vless-xhttp-enc.git && cd vless-xhttp-enc
DOMAIN=example.com ./install.sh
```

装完再按下面「前置」选一种把 443 接上。

## 前置（三选一）

- `Caddyfile` —— Caddy 独占 443，最简单
- `nginx.conf` —— 443 已被 nginx 占，加个 server block 就行（nginx >= 1.25.1）
- `Caddyfile.8443` —— 443 被占且暂时没有 DNS 记录时的过渡方案

## 手工部署（不用脚本）

照原包那套来，占位符自己填：

```bash
xray uuid        # -> UUID_HERE
xray vlessenc    # -> 取 X25519 那组的 decryption / encryption
```

然后把 `Caddyfile` 里的 `example.com`、`/xhttp-xxxxxx`，以及后端 inbounds 里的 `UUID_HERE`、`DECRYPTION` 换成自己的，三处路径必须一模一样。

### C 方案的原理

`Caddyfile.8443` 把手上一张有效证书（比如别的子域签好的）绑到 8443，客户端用 **IP 直连 + sni 指向证书域名**：

```
vless://UUID@1.2.3.4:8443?...&sni=old.example.com&host=old.example.com
```

证书域名**不需要解析** —— TLS 校验只比对 sni 和证书 CN，不查 DNS。适合换域名前的过渡，缺点是非标端口容易被 QoS。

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

链接里的 `encryption` 值是 base64url 字符集（`A-Za-z0-9-_`），在 query 里天然安全，不需要再做 URL 编码 —— 直接整串粘进去就行。

## 排错

- `xhttp` 路径返回 404 是正常的 —— Xray 对非 XHTTP 请求统一回 404，正好当伪装。
- 前置到后端必须 h2c（HTTP/2 明文）。Caddy 用 `h2c://`，nginx 用 `proxy_http_version 2`（>= 1.25.1）。
- Caddy 只写 `:8443` 不会启 TLS，必须写 `https://域名:8443` 或 `域名:8443`。
- 后端日志：`journalctl -u vless-xhttp -f`
