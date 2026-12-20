# Claude Secure Enclave

[English](README.md)

一个用于隔离 AI 编程 Agent 运行环境的 Debian 容器，旨在提供稳定、便于复用并具有安全控制的 Agent 工作环境：集成 Claude Code、Xray、VS Code CLI 和 OpenSSH Server，并提供可选的代理分流、SSH 公钥登录和带密码的 VS Code 网页入口。镜像不会包含你的 API 密钥、代理链接、SSH 私钥或用户目录。

镜像：`zfxmnb/claude-secure-enclave:latest`。当前构建支持 **linux/amd64** 和 **linux/arm64**；它是容器，不是虚拟机，也不应视为抵御容器内恶意 root 程序的安全边界。

## 快速启动：Windows PowerShell

先确保 Docker Desktop 正在运行，并创建要共享的目录。下面的示例只把网页绑定到本机：

```powershell
New-Item -ItemType Directory -Force 'D:\docker-claude-data' | Out-Null
$env:VSCODE_PASSWORD = '替换为自己的强密码'

docker run -d --name claude-secure-enclave --restart unless-stopped `
  --cap-add NET_ADMIN --device /dev/net/tun `
  -p 127.0.0.1:8080:8080 `
  -v enclave-home:/root `
  --mount 'type=bind,source=D:\docker-claude-data,target=/root/shared' `
  -e VSCODE_WEB_MODE=internal -e VSCODE_PASSWORD `
  zfxmnb/claude-secure-enclave:latest
```

访问 `https://127.0.0.1:8080`，用户名为 `vscode`，密码为 `VSCODE_PASSWORD`。首次启动 VS Code Server 需要联网下载服务组件，可能需要等待。网关自动生成自签名 TLS 证书，浏览器会提示证书不受信任；仅在确认连接目标和网络可信时继续。可通过 `docker logs claude-secure-enclave` 检查启动，服务日志位于容器的 `/run/uri-proxy/`。

上面的命令没有设置代理，容器使用 Docker 默认网络。要让可信局域网设备访问，可把 `-p 127.0.0.1:8080:8080` 改为 `-p 8080:8080`，并按需要配置 Windows 防火墙。不要将网页或 SSH 端口直接暴露到公网。

也可以使用 [GitHub 源码目录](https://github.com/zfxmnb/claude-secure-enclave)中的 `compose.yaml`，在同一目录设置环境变量后运行 `docker compose up -d`。Compose 默认将 SSH 和网页端口绑定到本机；`VSCODE_BIND_ADDRESS=0.0.0.0` 可按需启用局域网访问。更改环境变量后需重新创建容器：`docker compose up -d --force-recreate`。

### 不设置网页密码

`VSCODE_PASSWORD` 留空时服务仍会启动，并使用 VS Code 连接令牌保护访问。令牌会自动生成并保存在 `/root` 持久卷中，可在宿主机上读取：

```powershell
docker exec claude-secure-enclave cat /root/.config/enclave/vscode-connection-token
```

然后访问 `https://主机地址:8080/?tkn=令牌`。令牌等同于密码，可能出现在浏览器历史中，请妥善保管。也可设置 `VSCODE_CONNECTION_TOKEN` 指定至少 32 位的字母、数字或连字符令牌；设置 `VSCODE_PASSWORD` 时则使用网页密码认证。

网页入口默认选择英文，避免 `serve-web` 的本地化错位问题，镜像不会主动安装中文语言包。已有持久卷或浏览器中安装过的扩展会保留；如不需要，可在 VS Code 扩展界面卸载中文语言包。

### 时区示例

```powershell
$env:TZ = 'Asia/Shanghai'  # 也可使用 UTC、America/Los_Angeles 等 IANA 时区
docker compose up -d --force-recreate
docker exec claude-secure-enclave date '+%Y-%m-%d %H:%M:%S %Z %z'
```

启动时会验证 `TZ` 并更新容器内的 `/etc/localtime`、`/etc/timezone`；SSH 会话也会继承该时区。无效的时区会导致启动失败。时区和语言配置不会改变实际所在地。

## 可选：代理和模型服务

在创建容器前设置环境变量，再在 `docker run` 中添加对应的 `-e 变量名`，或使用 Compose：

```powershell
$env:PROXY_URI = '替换为服务商提供的代理 URI'
$env:PROXY_BYPASS_DOMAINS = 'geosite:cn,full:example.com'
$env:PROXY_BYPASS_CIDRS = 'geoip:cn'

$env:ANTHROPIC_BASE_URL = 'https://你的服务商兼容接口地址'
$env:ANTHROPIC_AUTH_TOKEN = '替换为该服务商的密钥'
$env:ANTHROPIC_MODEL = '替换为模型名称'
```

例如使用 Compose 时，设置这些变量后执行 `docker compose up -d --force-recreate`。服务商需提供兼容 Anthropic Messages API 的接口；具体地址、模型名及密钥类型以服务商文档为准。使用 Claude 订阅、Anthropic API 或第三方模型时，请分别遵循其账号和服务条款。

| 配置 | 作用 |
| --- | --- |
| `PROXY_URI` | 留空使用默认网络；设置后启动 Xray TUN 代理。支持常见 VLESS、VMess、Trojan、Shadowsocks URI，包含常见 TCP、WebSocket、gRPC、TLS/Reality 及部分 VLESS XHTTP/TLS 参数。不是所有分享链接参数均受支持；不支持的参数会拒绝启动。 |
| `PROXY_BYPASS_DOMAINS` | 逗号分隔的直连域名规则，如 `example.com`（含子域名）、`domain:example.com`、`full:api.example.com`、`geosite:cn`、`keyword:example`、`regexp:^api[.]example[.]com$`。正则表达式不能包含逗号。 |
| `PROXY_BYPASS_CIDRS` | 逗号分隔的直连目标 IP、CIDR 或 GeoIP 规则，如 `203.0.113.1,203.0.113.0/24,geoip:cn`。 |
| `ANTHROPIC_BASE_URL` | Anthropic 或兼容服务商的 API 地址。 |
| `ANTHROPIC_AUTH_TOKEN` / `ANTHROPIC_API_KEY` | 服务商要求的认证凭据；二选一，不可同时设置。 |
| `ANTHROPIC_MODEL` | 默认模型名称。未单独配置时，下面四个模型槽使用此值。 |
| `ANTHROPIC_DEFAULT_OPUS_MODEL`、`ANTHROPIC_DEFAULT_SONNET_MODEL`、`ANTHROPIC_DEFAULT_HAIKU_MODEL` | 分别覆盖 Claude Code 的模型槽。 |
| `CLAUDE_CODE_SUBAGENT_MODEL` | 子代理模型，默认使用 `ANTHROPIC_MODEL`。 |
| `CLAUDE_CODE_EFFORT_LEVEL`、`CLAUDE_CODE_AUTO_COMPACT_WINDOW` | Claude Code 推理力度和上下文压缩相关配置；需确认当前版本及模型服务商支持。 |

代理启用时，默认流量通过 Xray，白名单命中时直连；代理失败时，非白名单流量受到出站防火墙阻断。域名规则依赖 HTTP/TLS/QUIC 中可识别的域名，无法识别域名或直接访问 IP 时可能不命中；已连接的 Docker/局域网子网路由不保证按 GeoIP 白名单直连。DNS 使用经代理的 DoH；代理断开后，白名单域名的新解析也可能失败。启动代理前需要先通过 Docker 的默认 DNS 解析代理服务器域名。规则数据在每次容器启动时后台下载、校验；失败时保留上次可用数据，数据变化时 Xray 会短暂重载。日志：

```powershell
docker exec claude-secure-enclave cat /run/uri-proxy/geodata-update.log
```

GeoSite 使用 Xray 官方标准版，GeoIP 使用完整版，数据来自 [Xray 官方规则集](https://github.com/XTLS/Xray-rules-dat)。标准版包含 `geosite:cn` 等常用分类，不包含仅在扩展版中提供的 `*-expand` 分类。

## SSH 公钥登录

默认安装但不启动 SSH。先在客户端生成或准备好 SSH 密钥对，只把**公钥**传给容器，私钥留在客户端。PowerShell 示例：

```powershell
$env:SSH_ENABLED = '1'
$env:SSH_AUTHORIZED_KEY = (Get-Content "$HOME\.ssh\id_ed25519.pub" -Raw).Trim()
$env:VSCODE_PASSWORD = '替换为自己的强密码'
docker compose up -d --force-recreate
ssh -p 2222 root@127.0.0.1
```

使用本目录的 `compose.yaml` 时，SSH 默认绑定 `127.0.0.1:2222`。设置 `SSH_BIND_ADDRESS=0.0.0.0` 后重建容器可供可信局域网访问。使用 `docker run` 时需同时传入 `-e SSH_ENABLED -e SSH_AUTHORIZED_KEY -p 127.0.0.1:2222:22`。服务器只允许公钥登录，禁止密码和键盘交互认证；首次连接应核验 SSH 主机密钥指纹。主机密钥保存在 `/root/.ssh/enclave-hostkeys`，挂载 `enclave-home:/root` 后可跨容器重建保留。

| SSH / 网页配置 | 作用 |
| --- | --- |
| `SSH_ENABLED` | `1` 启动 SSH；默认 `0`。 |
| `SSH_AUTHORIZED_KEY` | SSH 客户端公钥；启用 SSH 时必填。切勿放入私钥。 |
| `SSH_BIND_ADDRESS`、`SSH_HOST_PORT` | Compose 发布 SSH 端口的宿主机地址与端口；默认 `127.0.0.1`、`2222`。 |
| `VSCODE_WEB_MODE` | `off`（镜像默认）不启动网页；`internal` 启动 HTTPS 网关并使用密码或连接令牌；`external` 启动带 VS Code 原生连接令牌的 HTTP 后端，供已有反向代理使用，切勿直接公开。 |
| `VSCODE_PASSWORD` | `internal` 模式可选；设置时使用网页密码认证，用户名固定为 `vscode`。 |
| `VSCODE_CONNECTION_TOKEN` | 未设置网页密码时可指定连接令牌；留空则自动生成并持久化。 |
| `VSCODE_BIND_ADDRESS`、`VSCODE_HOST_PORT` | Compose 发布 HTTPS 端口的宿主机地址与端口；默认 `127.0.0.1`、`8080`。 |
| `VSCODE_TUNNEL_ENABLED`、`VSCODE_TUNNEL_NAME` | 前者为 `1` 时启动 VS Code 隧道，默认关闭；登录需要用户自行完成。 |
| `TZ`、`LANG` | 时区和语言，默认 `America/Los_Angeles`、`en_US.UTF-8`；它们不改变实际所在地或保证服务地区合规。 |
| `SHARED_DIR` | Compose 的宿主机共享文件夹，默认当前目录下的 `shared`，映射为 `/root/shared`。 |

## 数据、安全和限制

- `/root` 使用 Docker 命名卷持久化；`/root/shared` 是单独的可读写宿主机目录。容器内的程序可以读取和修改共享目录。
- API 密钥、代理 URI 和网页密码作为容器环境变量传入；具有 Docker 管理权限的人可通过 Docker 配置查看。不要提交 `.env`、密钥或 SSH 私钥。怀疑泄露时应轮换相关密钥。
- 容器内 root 拥有 `NET_ADMIN`，可修改出站规则；防断线设计主要防意外泄漏，不抵御恶意或被攻陷的 root 进程。不要挂载 Docker socket 或整个 Windows 磁盘。
- 容器重启会保留本容器的下载规则文件；重新创建容器时先使用镜像内置的数据，再后台更新。挂载的 `/root` 数据和 SSH 主机密钥仍保留。
- Claude Code 原生安装不需要 Node.js 或 Python。本镜像不默认提供 npm、Node.js、Python 或 pip；VS Code Server 自带其内部运行时，但不会因此提供系统 `node` 命令。实测在同一 Debian 基础层上增加 Python 3.11 约增加 50 MB，再增加 Debian 的 Node.js 18 和 npm 约增加 323 MB（按 Docker 镜像 `.Size`，实际随仓库版本变化）。Node.js 18 已结束上游维护，需要开发环境时应使用扩展镜像安装仍受支持的版本。参考 [Node.js 发布状态](https://nodejs.org/en/about/previous-releases)。
- VS Code 和 Claude Code 是第三方软件，使用、分发和账号访问分别受其许可及服务条款约束。本项目与 Microsoft、Anthropic 及 Xray 无关联或背书。启用网页或隧道即接受 VS Code Server 的相应许可条款。参见 [Claude Code 许可](https://code.claude.com/docs/en/legal-and-compliance) 和 [VS Code Server 文档](https://code.visualstudio.com/docs/remote/vscode-server/)。

## 群晖 DSM / Container Manager

需要 **x86-64 或 ARM64** 架构的群晖设备、Container Manager 和可用的 `/dev/net/tun`；目前镜像不支持 32 位 ARM（`armv7`/`armhf`）群晖。TUN 和 `NET_ADMIN` 能力取决于 NAS 内核及配置，请勿用特权模式替代。

1. 在 NAS 上创建 `/volume1/docker/claude-enclave/home` 和 `/volume1/docker/claude-enclave/shared`。
2. 在 Container Manager 中创建项目，导入或粘贴 [群晖 Compose 示例](examples/synology-compose.yaml)，并按 NAS 的实际路径和端口修改。
3. 通过项目环境设置或受保护的 `.env` 文件设置 `VSCODE_PASSWORD`（推荐），或留空并使用连接令牌；按需设置 `TZ`、`PROXY_URI`、模型和 SSH 公钥。示例默认允许局域网访问网页，请通过 DSM 防火墙限制访问范围。
4. 启动项目，访问 `https://NAS_IP:8080`；首次下载 VS Code Server 可能需要几分钟。SSH 在提供公钥前不会启动。

这两个目录包含 Agent 设置、可能的凭据、SSH 主机密钥和共享文件，请限制访问并备份。自签名证书会导致浏览器告警，应优先配置受信任证书。[群晖 Project 文档](https://kb.synology.com/en-global/DSM/help/ContainerManager/docker_project)

## 从源码构建

本目录的 `src/` 是 URI 解析器源码；`scripts/fetch-assets.sh` 从官方来源获取 Claude Code、VS Code CLI、Xray 及规则数据，并在 Linux/WSL 使用 Go 编译解析器。需要 `go`、`curl`、`awk`、`unzip`、`gzip`、`tar` 和 `sha256sum`。默认仅准备当前宿主机架构（`linux/amd64` 或 `linux/arm64`）的二进制；如需多架构 Buildx 构建，可设置 `PLATFORMS=linux/amd64,linux/arm64`：

```sh
sh scripts/fetch-assets.sh
docker build -t zfxmnb/claude-secure-enclave:local .
```

脚本固定 Claude Code、Xray 与 VS Code CLI 的版本，并校验 Xray、Claude Code、VS Code 下载包和 Geo 数据校验值。Geo 数据取最新发布版。`assets/` 为构建产物，不应提交源码仓库；要更新组件版本，需同步更新版本及对应平台（`amd64`/`arm64`）的 VS Code SHA-256。Docker 构建环境需要能访问 Debian 软件源。生产发布前请审查依赖版本、软件许可与镜像层是否包含敏感信息。

GitHub Actions 在推送 `v*` 标签时发布 `latest` 和对应标签，也可手动触发。请在仓库 Actions secrets 中设置 `DOCKER_USERNAME`（`zfxmnb`）及 `DOCKER_PASSWORD`（具有 `read/write/delete` 权限的 Docker Hub Access Token，仓库说明同步组件需要这些权限）。工作流位于 [.github/workflows/docker-publish.yml](.github/workflows/docker-publish.yml)。
