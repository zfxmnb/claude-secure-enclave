# Claude Secure Enclave

[English](README.md)

一个可复用的 Debian 容器工作环境：在浏览器中打开 VS Code，使用 Claude Code 扩展或集成终端，让 Agent 的工具和工作目录运行在容器中，并按需通过 Xray 配置网络。镜像也可以单独作为 HTTP/SOCKS 代理容器使用。

镜像：`zfxmnb/claude-secure-enclave:latest`。当前构建支持 **linux/amd64** 和 **linux/arm64**；它是容器，不是虚拟机，也不应视为抵御容器内恶意 root 程序的安全边界。

## 主要功能

- **Claude 工作环境**：内置 Claude Code 命令行；在 VS Code 中安装 Claude Code 扩展后，可按习惯选择扩展界面或终端。
- **网页编辑器**：通过 HTTPS 网关访问 VS Code Server，也可使用 GitHub 登录的远程隧道。
- **网络控制**：可选 `PROXY_URI` 启用 Xray 路由、DNS、直连规则，以及针对非直连流量的断线阻断。
- **Mixed 代理**：可选 TCP 端口同时接收 HTTP、HTTPS CONNECT 和 SOCKS 客户端；可独立于网页编辑器和上游代理启用。
- **持久化工作目录**：按需挂载工作目录，可另用 `/root` 卷保存用户设置。

## 目录

- [快速启动](#最小启动windows-powershell)
- [使用场景](#使用场景)
- [完整启动配置](#完整启动配置windows-powershell)
- [代理和模型服务](#可选代理和模型服务)
- [环境变量](#环境变量)
- [数据、安全和限制](#数据安全和限制)
- [群晖 DSM / Container Manager](#群晖-dsm--container-manager)
- [从源码构建](#从源码构建)

> 镜像要求在容器网络命名空间内关闭 IPv6。示例 Compose 和 `docker run` 已设置两个 IPv6 sysctl；任何接口仍启用 IPv6 时，入口脚本会拒绝启动。容器和 Mixed 代理无法访问仅支持 IPv6 的目标；这不会关闭宿主机 IPv6。不要使用 host 网络。已有容器必须增加参数后重新创建。

## 组件如何配合

镜像内置 Claude Code **命令行**、VS Code CLI 和 Xray；VS Code 扩展不是预装的。容器内 `/root` 保存用户配置，`/root/shared` 是单独挂载的工作目录。

| 场景 | 启用方式 | 使用方法 |
| --- | --- | --- |
| Claude 命令行 | 配置模型凭据或按 Claude Code 提示登录；可选 `PROXY_URI` | `docker exec -it claude-secure-enclave claude`；也可在 VS Code 终端运行 `claude`。 |
| VS Code 网页 + Claude 扩展 | `VSCODE_WEB_MODE=internal`，`VSCODE_DISABLED=0` | 打开网页，进入扩展面板，搜索并安装 Anthropic 的 Claude Code 扩展；首次按提示登录。扩展并非预装。 |
| VS Code GitHub 隧道 | `VSCODE_DISABLED=0`、`VSCODE_TUNNEL_ENABLED=1` | 完成 GitHub 授权，通过 VS Code 输出的 `vscode.dev` 链接连接；可与网页入口同时使用。 |
| 仅提供 Mixed 代理 | `MIXED_PROXY_PORT=8888`、`VSCODE_DISABLED=1`，并映射端口 | 客户端通过 HTTP 或 SOCKS5 使用容器网络；不需要启动 VS Code。 |
| 容器和 Mixed 代理都走上游 | 同时设置 `PROXY_URI` 和 `MIXED_PROXY_PORT` | 容器出站与 Mixed 客户端请求遵循容器的代理及直连规则；不设置上游时使用 Docker 默认网络。 |

典型工作流是：浏览器 → VS Code Server → Claude Code 扩展或集成终端 → 容器网络 → 可选的 Xray 上游。在容器端运行的扩展或终端使用容器及其挂载目录中的文件和工具。此方式可减少 Agent 日常接触未挂载宿主文件的机会；Agent 仍可读取和修改其在容器内能访问的内容，包括共享目录和凭据。

`PROXY_URI` 是**容器出站使用的上游代理**；`MIXED_PROXY_PORT` 是**提供给客户端使用的入站代理端口**。开启其中一个不会自动开启另一个。网页扩展是否可用取决于 VS Code Server、扩展及浏览器的兼容性；工作区扩展可在容器端运行，纯 UI 扩展可能受网页端限制。扩展的登录、运行位置和配置可能与命令行不同，请根据扩展提示检查，不要假定每个扩展都会使用相同的模型配置。参考 [Claude Code 文档](https://code.claude.com/docs/en/overview)和 [VS Code Server 扩展限制](https://code.visualstudio.com/docs/remote/vscode-server/)。

> `MIXED_PROXY_PORT`、`VSCODE_DISABLED` 和强制关闭 IPv6 需要使用包含相应功能的镜像版本。若 Docker Hub 的 `latest` 尚未发布这些更改，请先按文末说明构建本地镜像，并将下面的镜像名改为本地标签。

## 最小启动：Windows PowerShell

先确保 Docker Desktop 正在运行，并创建要共享的目录。下面的示例只把网页绑定到本机：

```powershell
New-Item -ItemType Directory -Force 'D:\docker-claude-data' | Out-Null
$env:VSCODE_PASSWORD = '替换为自己的强密码'

docker run -d --name claude-secure-enclave --restart unless-stopped `
  --cap-add NET_ADMIN --device /dev/net/tun `
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 `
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

## 使用场景

### Claude Code + VS Code + 可选上游代理

1. 按[最小启动](#最小启动windows-powershell)运行容器；如需上游代理或模型服务，在[完整启动配置](#完整启动配置windows-powershell)中填写 `PROXY_URI` 和模型参数。`PROXY_URI` 可留空，此时使用 Docker 默认网络。
2. 打开 VS Code 网页并进入 `/root/shared`，在扩展面板搜索并安装 Anthropic 的 **Claude Code** 扩展；镜像不预装该扩展。如有安装位置选项，选择容器或远程工作区，然后按提示登录或配置服务商。
3. 可在 Claude 扩展界面使用，也可打开 VS Code 集成终端运行 `claude`；两种方式都可处理挂载的工作目录。请确认扩展运行位置，并分别检查扩展和命令行使用的账号、版本与模型配置，不假定它们完全相同。

VS Code Server 和扩展首次安装可能需要联网；具体功能取决于扩展和浏览器兼容性。参见 [Claude Code 文档](https://code.claude.com/docs/en/overview)和 [VS Code Server 文档](https://code.visualstudio.com/docs/remote/vscode-server/)。

### 单独用作 Mixed 代理容器

下面单独启动代理容器，不启动 VS Code。容器端口为 `8888`，本机映射为 `8890`，可与完整配置示例并存。填写 `PROXY_URI` 使用上游；留空则使用 Docker 默认网络：

```powershell
$env:PROXY_URI = ''  # 可选：服务商提供的代理 URI
docker run -d --name enclave-proxy --restart unless-stopped `
  --cap-add NET_ADMIN --device /dev/net/tun `
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 `
  -p 127.0.0.1:8890:8888 `
  -e "PROXY_URI=$env:PROXY_URI" -e MIXED_PROXY_PORT=8888 -e VSCODE_DISABLED=1 `
  zfxmnb/claude-secure-enclave:latest

curl.exe -x http://127.0.0.1:8890 https://example.com
curl.exe -x socks5h://127.0.0.1:8890 https://example.com
```

`socks5h` 让代理解析目标域名。只有配置为使用此代理的客户端流量才经过它；当前未启用 SOCKS UDP。该代理无认证且客户端到代理的连接不加密，请保持本机绑定，或在可信局域网中用防火墙限制来源，切勿暴露到公网。上游直连规则和 DNS 限制见[代理和模型服务](#可选代理和模型服务)。

## 完整启动配置：Windows PowerShell

下面的例子同时配置网页、Mixed 代理、可选上游、模型和 SSH 开关。先替换网页密码；其他空值按需填写。`PROXY_URI` 留空时使用 Docker 默认网络；两种模型凭据只能选一种，均留空时可在 Claude 中按提示登录。隧道和 SSH 默认关闭，不影响其他功能。

```powershell
New-Item -ItemType Directory -Force 'D:\docker-claude-data' | Out-Null
$env:TZ = 'America/Los_Angeles'
$env:LANG = 'en_US.UTF-8'
$env:PROXY_URI = ''                 # 可选：VLESS、VMess、Trojan 或 Shadowsocks URI
$env:PROXY_BYPASS_DOMAINS = ''      # 例如 geosite:cn,full:example.com
$env:PROXY_BYPASS_CIDRS = ''        # 例如 geoip:cn
$env:MIXED_PROXY_PORT = '8888'
$env:VSCODE_DISABLED = '0'
$env:VSCODE_WEB_MODE = 'internal'
$env:VSCODE_PASSWORD = '替换为强密码'
$env:VSCODE_CONNECTION_TOKEN = ''
$env:VSCODE_TUNNEL_ENABLED = '0'    # 使用隧道时改为 1
$env:VSCODE_TUNNEL_NAME = 'claude-enclave'
$env:SSH_ENABLED = '0'
$env:SSH_AUTHORIZED_KEY = ''        # SSH_ENABLED=1 时填写公钥
$env:ANTHROPIC_BASE_URL = ''        # 可选：兼容 Anthropic API 的地址
$env:ANTHROPIC_AUTH_TOKEN = ''      # 与 ANTHROPIC_API_KEY 二选一
$env:ANTHROPIC_API_KEY = ''
$env:ANTHROPIC_MODEL = ''
$env:ANTHROPIC_DEFAULT_OPUS_MODEL = ''
$env:ANTHROPIC_DEFAULT_SONNET_MODEL = ''
$env:ANTHROPIC_DEFAULT_HAIKU_MODEL = ''
$env:CLAUDE_CODE_SUBAGENT_MODEL = ''
$env:CLAUDE_CODE_EFFORT_LEVEL = ''
$env:CLAUDE_CODE_AUTO_COMPACT_WINDOW = ''

docker run -d --name claude-secure-enclave --restart unless-stopped `
  --cap-add NET_ADMIN --device /dev/net/tun `
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 `
  -p 127.0.0.1:8080:8080 `
  -p "127.0.0.1:$($env:MIXED_PROXY_PORT):$($env:MIXED_PROXY_PORT)" `
  -p 127.0.0.1:2222:22 `
  -v enclave-home:/root `
  --mount 'type=bind,source=D:\docker-claude-data,target=/root/shared' `
  -e TZ -e LANG -e PROXY_URI -e PROXY_BYPASS_DOMAINS -e PROXY_BYPASS_CIDRS `
  -e MIXED_PROXY_PORT -e VSCODE_DISABLED -e VSCODE_WEB_MODE -e VSCODE_PASSWORD `
  -e VSCODE_CONNECTION_TOKEN -e VSCODE_TUNNEL_ENABLED -e VSCODE_TUNNEL_NAME `
  -e SSH_ENABLED -e SSH_AUTHORIZED_KEY -e ANTHROPIC_BASE_URL `
  -e ANTHROPIC_AUTH_TOKEN -e ANTHROPIC_API_KEY -e ANTHROPIC_MODEL `
  -e ANTHROPIC_DEFAULT_OPUS_MODEL -e ANTHROPIC_DEFAULT_SONNET_MODEL `
  -e ANTHROPIC_DEFAULT_HAIKU_MODEL -e CLAUDE_CODE_SUBAGENT_MODEL `
  -e CLAUDE_CODE_EFFORT_LEVEL -e CLAUDE_CODE_AUTO_COMPACT_WINDOW `
  zfxmnb/claude-secure-enclave:latest
```

访问 `https://127.0.0.1:8080`，用户名 `vscode`；首次需确认自签名证书。Mixed 地址为 `http://127.0.0.1:8888` 或 `socks5h://127.0.0.1:8888`。示例只绑定本机；局域网访问需改绑定地址并限制防火墙来源。Mixed 无认证、传输不加密，不要暴露到公网。关闭 Mixed 时清空变量并删除对应 `-p` 行。端口、环境变量或挂载变更需要**重新创建容器**，不是简单重启；保留 `enclave-home` 卷和共享目录可保留配置与文件。若已有同名容器，请先妥善处理后再执行；上述命令不会自动替换它。

首次使用 GitHub 隧道，可在容器运行后执行 `docker exec -it claude-secure-enclave code tunnel user login --provider github`，按提示授权，再重启已设置 `VSCODE_TUNNEL_ENABLED=1` 的容器；查看 `docker exec claude-secure-enclave cat /run/uri-proxy/vscode-tunnel.log` 获取状态和链接。`VSCODE_DISABLED=1` 会覆盖网页及自动隧道设置。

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

代理启用时，默认流量通过 Xray，白名单命中时直连；代理失败时，非白名单流量受到出站防火墙阻断。域名规则依赖 HTTP/TLS/QUIC 中可识别的域名，无法识别域名或直接访问 IP 时可能不命中；已连接的 Docker/局域网子网路由不保证按 GeoIP 白名单直连。DNS 使用经代理的 DoH；代理断开后，白名单域名的新解析也可能失败。启动代理前需要先通过 Docker 的默认 DNS 解析代理服务器域名。规则数据在每次容器启动时后台下载、校验；失败时保留上次可用数据，数据变化时 Xray 会短暂重载。日志：

```powershell
docker exec claude-secure-enclave cat /run/uri-proxy/geodata-update.log
```

需要提供混合代理时，创建容器时增加 `-e MIXED_PROXY_PORT=8888 -p 127.0.0.1:8888:8888`，客户端可使用 `http://127.0.0.1:8888` 或 `socks5h://127.0.0.1:8888`。Compose 用户可设置 `MIXED_PROXY_PORT=8888`，取消示例端口映射的注释并重新创建容器。请求使用容器网络：配置了 `PROXY_URI` 时遵循代理和直连规则，否则使用 Docker 默认网络；SOCKS UDP 未启用。**该代理没有认证，也不加密客户端到代理的连接，不要暴露到公网或不可信网络。**如需局域网访问，请绑定合适的局域网地址并用宿主机防火墙限制来源。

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

## 环境变量

| 配置 | 作用 |
| --- | --- |
| `PROXY_URI` | 留空使用默认网络；设置后启动 Xray TUN 代理。支持常见 VLESS、VMess、Trojan、Shadowsocks URI，包含常见 TCP、WebSocket、gRPC、TLS/Reality 及部分 VLESS XHTTP/TLS 参数。不是所有分享链接参数均受支持；不支持的参数会拒绝启动。 |
| `PROXY_BYPASS_DOMAINS` | 逗号分隔的直连域名规则，如 `example.com`（含子域名）、`domain:example.com`、`full:api.example.com`、`geosite:cn`、`keyword:example`、`regexp:^api[.]example[.]com$`。正则表达式不能包含逗号。 |
| `PROXY_BYPASS_CIDRS` | 逗号分隔的直连 IPv4 地址、IPv4 CIDR 或 GeoIP 规则（不支持 IPv6 地址或网段），如 `203.0.113.1,203.0.113.0/24,geoip:cn`。 |
| `MIXED_PROXY_PORT` | 可选混合代理 TCP 端口，同一端口支持 HTTP、HTTPS CONNECT、SOCKS4/4a/5；留空且旧变量未设置时不启用。 |
| `HTTP_PROXY_PORT` | `MIXED_PROXY_PORT` 的旧变量别名；同时设置时两者必须一致。代理无身份认证，需单独映射端口并限制访问来源。 |
| `ANTHROPIC_BASE_URL` | Anthropic 或兼容服务商的 API 地址。 |
| `ANTHROPIC_AUTH_TOKEN` / `ANTHROPIC_API_KEY` | 服务商要求的认证凭据；二选一，不可同时设置。 |
| `ANTHROPIC_MODEL` | 默认模型名称。未单独配置时，下面四个模型槽使用此值。 |
| `ANTHROPIC_DEFAULT_OPUS_MODEL`、`ANTHROPIC_DEFAULT_SONNET_MODEL`、`ANTHROPIC_DEFAULT_HAIKU_MODEL` | 分别覆盖 Claude Code 的模型槽。 |
| `CLAUDE_CODE_SUBAGENT_MODEL` | 子代理模型，默认使用 `ANTHROPIC_MODEL`。 |
| `CLAUDE_CODE_EFFORT_LEVEL`、`CLAUDE_CODE_AUTO_COMPACT_WINDOW` | Claude Code 推理力度和上下文压缩相关配置；需确认当前版本及模型服务商支持。 |
| `SSH_ENABLED` | `1` 启动 SSH；默认 `0`。 |
| `SSH_AUTHORIZED_KEY` | SSH 客户端公钥；启用 SSH 时必填。切勿放入私钥。 |
| `SSH_BIND_ADDRESS`、`SSH_HOST_PORT` | Compose 发布 SSH 端口的宿主机地址与端口；默认 `127.0.0.1`、`2222`。 |
| `VSCODE_WEB_MODE` | `off`（镜像默认）不启动网页；`internal` 启动 HTTPS 网关并使用密码或连接令牌；`external` 启动带 VS Code 原生连接令牌的 HTTP 后端，供已有反向代理使用，切勿直接公开。 |
| `VSCODE_DISABLED` | 设置为 `1` 时强制关闭 VS Code 网页服务及隧道，优先于密码、网页模式和隧道开关；默认 `0`。 |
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
