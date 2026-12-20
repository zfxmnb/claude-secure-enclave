# Claude Secure Enclave

A reusable Debian workspace for Claude Code. Open VS Code in your browser, use the Claude Code extension or integrated terminal, and keep the agent’s tools and workspace in a container with optional Xray routing. The same image can also run as a standalone HTTP/SOCKS proxy.

This is a Docker container, not a virtual machine or a security boundary against a malicious root process. Review the [security limitations](#security-and-limitations) before granting an agent access to sensitive files or credentials.

**Image:** `zfxmnb/claude-secure-enclave:latest` · **Architectures:** `linux/amd64`, `linux/arm64` · [中文说明](README.zh-CN.md)

## Features

- **Claude workspace:** Claude Code CLI is included. Install the Claude Code extension in VS Code and choose the extension or terminal for your work.
- **Web editor:** VS Code Server can be accessed through an HTTPS gateway or a GitHub-authenticated tunnel.
- **Controlled networking:** an optional `PROXY_URI` configures Xray routing, DNS, bypass rules, and a fail-closed firewall for non-bypass traffic.
- **Mixed proxy:** an optional TCP port accepts HTTP, HTTPS CONNECT, and SOCKS clients on one port; it can run with or without the editor and upstream proxy.
- **Persistent workspace:** mount only the directory needed for a task, plus an optional `/root` volume for settings.

## Contents

- [Quick start](#quick-start)
- [Use cases](#use-cases)
- [Complete configuration](#complete-configuration)
- [Configuration examples](#configuration-examples)
- [Environment variables](#environment-variables)
- [Security and limitations](#security-and-limitations)
- [Build and publish](#build-and-publish)

> This image requires IPv6 to be disabled in the container network namespace. The supplied Compose files and `docker run` examples configure both IPv6 sysctls. The entrypoint refuses to start if any interface still has IPv6 enabled. The container and Mixed proxy cannot reach IPv6-only destinations. This does not disable IPv6 on the host; do not use host networking. Existing containers must be recreated with the sysctls.

## How the components fit together

The image includes the Claude Code **CLI**, VS Code CLI, and Xray. VS Code extensions are installed separately. `/root` holds user configuration; `/root/shared` is a separately mounted workspace.

| Use case | Settings | How to use it |
| --- | --- | --- |
| Claude CLI | Supply model credentials or sign in when prompted; `PROXY_URI` is optional | Run `docker exec -it claude-secure-enclave claude`, or run `claude` in the VS Code terminal. |
| VS Code web + Claude extension | `VSCODE_WEB_MODE=internal`, `VSCODE_DISABLED=0` | Open the web editor, search Extensions for Anthropic's Claude Code extension, install it, and follow its sign-in prompts. The extension is not preinstalled. |
| VS Code GitHub tunnel | `VSCODE_DISABLED=0`, `VSCODE_TUNNEL_ENABLED=1` | Authorize GitHub and connect using the `vscode.dev` link. The web gateway may also be enabled. |
| Mixed proxy only | `MIXED_PROXY_PORT=8888`, `VSCODE_DISABLED=1`, and a published port | Clients use HTTP or SOCKS5 to access the container network without starting VS Code. |
| Upstream proxy + Mixed | Set both `PROXY_URI` and `MIXED_PROXY_PORT` | Container and Mixed-client traffic follow container proxy and bypass rules. Without an upstream URI, Docker networking is used. |

A typical workspace flow is: browser → VS Code Server → Claude Code extension or integrated terminal → container network → optional Xray upstream. Workspace files and tools used by a container-side extension or terminal are in the container and its mounts. This setup reduces routine access to unmounted host files, but the agent can read and change anything it can access inside the container, including mounted files and credentials.

`PROXY_URI` configures the container's **outbound upstream**; `MIXED_PROXY_PORT` enables an **inbound client proxy**. They are independent. Web extension support depends on the extension, VS Code Server, and browser: workspace extensions can run in the container, while pure UI extensions may be limited on the web. Extension login, execution location, and settings can differ from the CLI; check the extension's instructions instead of assuming all extensions inherit the same model settings. See [Claude Code](https://code.claude.com/docs/en/overview) and [VS Code Server extension limitations](https://code.visualstudio.com/docs/remote/vscode-server/).

> `MIXED_PROXY_PORT`, `VSCODE_DISABLED`, and mandatory IPv6 disablement require an image version containing these features. If Docker Hub `latest` does not contain them yet, build locally as described below and substitute the local tag in the examples.

## Quick start

On Linux, create a workspace and set a web password in your shell:

```sh
mkdir -p "$HOME/agent-workspace"
export VSCODE_PASSWORD='replace-with-a-strong-password'

docker run -d --name claude-secure-enclave --restart unless-stopped \
  --cap-add NET_ADMIN --device /dev/net/tun \
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 \
  -p 127.0.0.1:8080:8080 \
  -v enclave-home:/root \
  --mount "type=bind,source=$HOME/agent-workspace,target=/root/shared" \
  -e VSCODE_WEB_MODE=internal -e VSCODE_PASSWORD \
  zfxmnb/claude-secure-enclave:latest
```

Visit `https://127.0.0.1:8080`. The username is `vscode`; the password is the value you provided. The gateway generates a self-signed certificate, so the browser will warn that it is not trusted. Continue only after verifying the destination and network. The first launch downloads VS Code Server and may take a few minutes.

By default this example uses Docker's normal network. To allow trusted LAN clients, bind the web port to a suitable host address instead of `127.0.0.1` and configure the host firewall. Avoid exposing the web or SSH port directly to the internet.

Alternatively, clone this repository, set the desired environment variables, and run `docker compose up -d`. The included [compose.yaml](compose.yaml) binds the web and SSH ports to localhost by default. Set `VSCODE_BIND_ADDRESS=0.0.0.0` only when LAN access is intended. After changing environment variables, recreate the container with `docker compose up -d --force-recreate`.

### Start without a web password

If `VSCODE_PASSWORD` is empty, the HTTPS gateway starts without HTTP Basic authentication, but VS Code requires a connection token. The token is generated automatically and persists in the `/root` volume. Read it locally and open `https://HOST:8080/?tkn=YOUR_TOKEN`:

```sh
docker exec claude-secure-enclave cat /root/.config/enclave/vscode-connection-token
```

Treat the token as a password: it grants access to the root workspace and can appear in browser history. Alternatively, set `VSCODE_CONNECTION_TOKEN` to a long, random value of at least 32 ASCII letters, digits, or hyphens. When `VSCODE_PASSWORD` is set, the gateway uses that password instead.

The web gateway defaults to English to avoid an upstream `serve-web` localization issue. It does not install a Chinese language pack. Existing browser settings or extensions stored in the persistent volume are retained; uninstall the language pack from VS Code if it was previously installed and is not wanted.

## Use cases

### Claude Code in VS Code with an optional upstream proxy

1. Start the [quick-start container](#quick-start), or use the [complete configuration](#complete-configuration) to add `PROXY_URI` and your model provider settings. Setting `PROXY_URI` is optional; an empty value uses Docker networking.
2. Open the HTTPS editor, open `/root/shared`, and install **Claude Code** by Anthropic from the Extensions view. The extension is not bundled. Choose the container/remote installation when offered, then follow its sign-in or provider setup.
3. Use Claude through the extension's interface, or open the VS Code integrated terminal and run `claude`. Both workflows can work on the mounted workspace. Confirm the extension runs in the intended environment and check its provider settings separately; extension and CLI versions, credentials, and settings may differ.

VS Code Server and extensions may need network access for their first download. Browser and extension compatibility varies; see [Claude Code](https://code.claude.com/docs/en/overview) and [VS Code Server](https://code.visualstudio.com/docs/remote/vscode-server/).

### Standalone Mixed proxy

This separate container does not start VS Code. It listens on container port `8888`, published on local host port `8890` so it can coexist with the full example. Fill `PROXY_URI` to use an upstream, or leave it empty for Docker networking:

```sh
export PROXY_URI='' # optional: provider URI
docker run -d --name enclave-proxy --restart unless-stopped \
  --cap-add NET_ADMIN --device /dev/net/tun \
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 \
  -p 127.0.0.1:8890:8888 \
  -e PROXY_URI -e MIXED_PROXY_PORT=8888 -e VSCODE_DISABLED=1 \
  zfxmnb/claude-secure-enclave:latest

curl -x http://127.0.0.1:8890 https://example.com
curl -x socks5h://127.0.0.1:8890 https://example.com
```

`socks5h` asks the proxy to resolve the destination hostname. The proxy only carries traffic configured to use it, and SOCKS UDP is disabled. It has no authentication or transport encryption: keep the port local or restrict a trusted LAN with a firewall; never expose it to the internet. See [proxy and routing](#proxy-and-routing) for bypass and DNS limits.

## Complete configuration

This Linux example configures web access, Mixed proxy, optional upstream, model settings, and SSH. Replace the web password. Leave the upstream empty for Docker networking. Set at most one model credential; if both are empty, sign in to Claude when prompted. Tunnel and SSH are off by default. For Windows, see the complete PowerShell example in the [Chinese README](README.zh-CN.md).

```sh
mkdir -p "$HOME/agent-workspace"
umask 077
cat > enclave.env <<'EOF'
TZ=America/Los_Angeles
LANG=en_US.UTF-8
PROXY_URI=
PROXY_BYPASS_DOMAINS=
PROXY_BYPASS_CIDRS=
MIXED_PROXY_PORT=8888
VSCODE_DISABLED=0
VSCODE_WEB_MODE=internal
VSCODE_PASSWORD=replace-with-a-strong-password
VSCODE_CONNECTION_TOKEN=
VSCODE_TUNNEL_ENABLED=0
VSCODE_TUNNEL_NAME=claude-enclave
SSH_ENABLED=0
SSH_AUTHORIZED_KEY=
ANTHROPIC_BASE_URL=
ANTHROPIC_AUTH_TOKEN=
ANTHROPIC_API_KEY=
ANTHROPIC_MODEL=
ANTHROPIC_DEFAULT_OPUS_MODEL=
ANTHROPIC_DEFAULT_SONNET_MODEL=
ANTHROPIC_DEFAULT_HAIKU_MODEL=
CLAUDE_CODE_SUBAGENT_MODEL=
CLAUDE_CODE_EFFORT_LEVEL=
CLAUDE_CODE_AUTO_COMPACT_WINDOW=
EOF

docker run -d --name claude-secure-enclave --restart unless-stopped \
  --cap-add NET_ADMIN --device /dev/net/tun \
  --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1 \
  -p 127.0.0.1:8080:8080 -p 127.0.0.1:8888:8888 -p 127.0.0.1:2222:22 \
  -v enclave-home:/root \
  --mount "type=bind,source=$HOME/agent-workspace,target=/root/shared" \
  --env-file enclave.env zfxmnb/claude-secure-enclave:latest
```

Open `https://127.0.0.1:8080` as `vscode`; verify the self-signed certificate. The Mixed endpoints are `http://127.0.0.1:8888` and `socks5h://127.0.0.1:8888`. Bindings are local only. For LAN access, bind to the intended host address and restrict access with a firewall. Mixed is unauthenticated and unencrypted; never publish it to the internet. If you change its port, change both sides of its `-p` mapping; to disable it, leave the variable empty and remove that mapping. Environment, port, or mount changes require **recreating** the container, not just restarting it. Retain `enclave-home` and the workspace to keep data. If the container name is already in use, handle the existing container before running this command. Protect and never commit `enclave.env`.

For a first GitHub tunnel login, run `docker exec -it claude-secure-enclave code tunnel user login --provider github` and complete authorization. With `VSCODE_TUNNEL_ENABLED=1` configured, restart the container and inspect `docker exec claude-secure-enclave cat /run/uri-proxy/vscode-tunnel.log` for its status and link. `VSCODE_DISABLED=1` overrides both the web and automatic tunnel settings.

## Configuration examples

Values below are examples. Keep real credentials in your own environment or a protected, untracked `.env` file. Docker administrators can inspect container environment variables.

### Time zone and language

Set an IANA time zone when creating the container. The default is `America/Los_Angeles`:

```sh
export TZ=Asia/Shanghai       # alternatives: UTC, America/Los_Angeles
export LANG=en_US.UTF-8
docker compose up -d --force-recreate
docker exec claude-secure-enclave date '+%Y-%m-%d %H:%M:%S %Z %z'
```

Startup validates `TZ`, updates `/etc/localtime` and `/etc/timezone`, and passes it to SSH sessions. An invalid zone causes startup to fail. Time zone and locale settings do not change your physical location or establish eligibility for any service.

### Proxy and routing

```sh
export PROXY_URI='vless://replace-with-your-provider-uri'
export PROXY_BYPASS_DOMAINS='geosite:cn,domain:example.com,full:api.example.org'
export PROXY_BYPASS_CIDRS='geoip:cn,203.0.113.0/24'
docker compose up -d --force-recreate
```

Without `PROXY_URI`, the container uses the default Docker network. With it, Xray sends ordinary traffic through the proxy; matching bypass rules use direct connections, and the firewall blocks non-bypass traffic if the proxy fails. Supported URI formats include common VLESS, VMess, Trojan, and Shadowsocks configurations, with selected TCP, WebSocket, gRPC, TLS/Reality, and VLESS XHTTP/TLS parameters. Unsupported parameters are rejected; not every provider URI is supported.

Domain rules are comma-separated and accept a domain suffix, `domain:`, `full:`, `geosite:`, `keyword:`, or `regexp:`. Regex rules cannot contain commas. IP rules accept IPv4 addresses, IPv4 CIDRs, and `geoip:` categories; IPv6 addresses and CIDRs are rejected. The standard GeoSite dataset includes `geosite:cn` and other common categories; expanded-only categories are not included. GeoIP uses the full dataset.

Domain rules rely on recognizable HTTP/TLS/QUIC metadata; encrypted or absent domain information and direct IP connections may not match. Docker/LAN connected subnets are not guaranteed to follow GeoIP bypass rules. DNS uses DoH through the proxy, so new DNS lookups can fail during an outage even for bypassed domains. Before the firewall is enabled, the proxy server hostname is resolved using Docker's default DNS. Rule data is checked in the background at every container start; failed downloads retain the previous data. Changed, validated data briefly reloads Xray.

```sh
docker exec claude-secure-enclave cat /run/uri-proxy/geodata-update.log
```

### Optional HTTP and SOCKS proxy

Set `MIXED_PROXY_PORT` to a port from 1 to 65535 to start an unauthenticated HTTP/HTTPS CONNECT and SOCKS4/4a/5 proxy on the same TCP port. Leave it empty to disable it. `HTTP_PROXY_PORT` remains supported as a legacy alias; if both are set, their values must match. Proxy requests use the container's network: `PROXY_URI` and bypass rules apply when configured; otherwise Docker's normal network is used. SOCKS UDP is disabled.

For example, when creating a container add `-e MIXED_PROXY_PORT=8888 -p 127.0.0.1:8888:8888`, then use `curl -x http://127.0.0.1:8888 https://example.com` or `curl -x socks5h://127.0.0.1:8888 https://example.com`. With Compose, set `MIXED_PROXY_PORT=8888`, uncomment the proxy port mapping, and recreate the container. For LAN access, bind the host port to an appropriate LAN address and restrict clients with the host firewall. **The proxy has no authentication and is not encrypted: never expose it to the internet or an untrusted network.**

Set `VSCODE_DISABLED=1` to prevent both VS Code web and tunnel services from starting, regardless of `VSCODE_PASSWORD`, `VSCODE_WEB_MODE`, and `VSCODE_TUNNEL_ENABLED`.

### Model provider

Use your own provider credentials and an Anthropic-compatible API endpoint. For example, DeepSeek documents the following integration:

```sh
export ANTHROPIC_BASE_URL='https://api.deepseek.com/anthropic'
export ANTHROPIC_AUTH_TOKEN='your-deepseek-api-key'
export ANTHROPIC_MODEL='your-provider-model-name'
docker compose up -d --force-recreate
```

For the official Anthropic API, set `ANTHROPIC_API_KEY` to your own Anthropic API key and use the provider's documented endpoint/model settings. Do not set `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` at the same time. Model slots default to `ANTHROPIC_MODEL` when not set separately. Subscription sign-in, API billing, and third-party provider billing are different; follow the relevant provider's terms and supported-region rules.

### SSH with a public key

SSH is installed but disabled by default. Generate a key on your client if needed (`ssh-keygen -t ed25519`), then pass **only the public key**:

```sh
export SSH_ENABLED=1
export SSH_AUTHORIZED_KEY="$(cat "$HOME/.ssh/id_ed25519.pub")"
docker compose up -d --force-recreate
ssh -p 2222 root@127.0.0.1
```

For `docker run`, add `-e SSH_ENABLED -e SSH_AUTHORIZED_KEY -p 127.0.0.1:2222:22`. Password and keyboard-interactive authentication are disabled. The SSH host key lives under `/root/.ssh/enclave-hostkeys` and is retained when the `/root` volume is retained. Verify the host fingerprint on first connection. For a trusted LAN, set `SSH_BIND_ADDRESS=0.0.0.0` in Compose and configure the firewall.

### Windows PowerShell

```powershell
New-Item -ItemType Directory -Force 'D:\docker-claude-data' | Out-Null
$env:SHARED_DIR = 'D:\docker-claude-data'
$env:VSCODE_PASSWORD = 'replace-with-a-strong-password'
$env:TZ = 'America/Los_Angeles'
docker compose up -d
```

Optional proxy and SSH configuration uses `$env:PROXY_URI`, `$env:SSH_ENABLED = '1'`, and `$env:SSH_AUTHORIZED_KEY = (Get-Content "$env:USERPROFILE\.ssh\id_ed25519.pub" -Raw).Trim()`. Recreate the container after changing them.

### Synology DSM / Container Manager

Use an **x86-64 or ARM64 NAS** with DSM Container Manager and a working `/dev/net/tun`. 32-bit ARM (`armv7`/`armhf`) NAS devices are not supported. Availability of TUN and `NET_ADMIN` depends on the NAS kernel and configuration; do not enable privileged mode as a substitute.

1. Create `/volume1/docker/claude-enclave/home` and `/volume1/docker/claude-enclave/shared` using File Station or an administrator account.
2. In Container Manager, create a **Project** and load or paste [examples/synology-compose.yaml](examples/synology-compose.yaml). Adjust the volume paths and port binding for your NAS.
3. Supply a strong `VSCODE_PASSWORD` (recommended), or leave it empty to use a connection token, along with any optional `PROXY_URI`, model, SSH, and `TZ` values through the project's environment settings or a protected `.env` file alongside the Compose file. Do not commit that file. The example binds the web port to all NAS interfaces for LAN use; restrict it with the DSM firewall and use only trusted networks.
4. Start the project, then open `https://NAS_IP:8080`. First startup may take several minutes. SSH is disabled until a public key is provided.

The example uses bind mounts for both `/root` and `/root/shared`, so those NAS paths contain agent settings, credentials, SSH host keys, and workspace files. Back them up and restrict access. A publicly trusted certificate or trusted private PKI is preferable to bypassing certificate warnings. See [Synology's Project documentation](https://kb.synology.com/en-global/DSM/help/ContainerManager/docker_project).

## Environment variables

| Variable | Purpose / default |
| --- | --- |
| `TZ` | IANA time zone; default `America/Los_Angeles`. |
| `LANG` | Locale; default `en_US.UTF-8`. |
| `PROXY_URI` | Proxy share URI; empty means default Docker networking. |
| `PROXY_BYPASS_DOMAINS` | Comma-separated domain rules to route directly. |
| `PROXY_BYPASS_CIDRS` | Comma-separated IP, CIDR, or GeoIP rules to route directly. |
| `MIXED_PROXY_PORT` | Optional unauthenticated HTTP/HTTPS CONNECT and SOCKS proxy TCP port; empty disables it unless the legacy alias is set. |
| `HTTP_PROXY_PORT` | Legacy alias of `MIXED_PROXY_PORT`; if both are set, their values must match. Publish the port separately and restrict access. |
| `SSH_ENABLED` | `1` enables SSH; default `0`. |
| `SSH_AUTHORIZED_KEY` | Required SSH client public key when SSH is enabled. Never put a private key here. |
| `VSCODE_WEB_MODE` | `off` (image default), `internal` (HTTPS with password or connection token), or `external` (token-protected HTTP backend for an existing reverse proxy). Do not expose `external` mode directly. |
| `VSCODE_DISABLED` | `1` disables both VS Code web and tunnel services regardless of other VS Code settings; default `0`. |
| `VSCODE_PASSWORD` | Optional for `internal`; when set, enables HTTP Basic authentication with username `vscode`. |
| `VSCODE_CONNECTION_TOKEN` | Optional token for `internal` when the password is empty; a random persistent token is generated if unset. |
| `VSCODE_TUNNEL_ENABLED` | `1` starts a VS Code tunnel; default `0`. Authentication is completed by the user. |
| `VSCODE_TUNNEL_NAME` | Tunnel name; default `debian-claude`. |
| `ANTHROPIC_BASE_URL` | Official or compatible model provider API endpoint. |
| `ANTHROPIC_AUTH_TOKEN`, `ANTHROPIC_API_KEY` | Provider credential; use only one. |
| `ANTHROPIC_MODEL` | Default model. |
| `ANTHROPIC_DEFAULT_OPUS_MODEL`, `ANTHROPIC_DEFAULT_SONNET_MODEL`, `ANTHROPIC_DEFAULT_HAIKU_MODEL` | Optional model-slot overrides; default to `ANTHROPIC_MODEL`. |
| `CLAUDE_CODE_SUBAGENT_MODEL` | Optional subagent model; defaults to `ANTHROPIC_MODEL`. |
| `CLAUDE_CODE_EFFORT_LEVEL`, `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | Optional Claude Code settings; confirm support with your provider and version. |
| `SSH_BIND_ADDRESS`, `SSH_HOST_PORT` | Compose host SSH address/port; defaults `127.0.0.1` / `2222`. |
| `VSCODE_BIND_ADDRESS`, `VSCODE_HOST_PORT` | Compose host web address/port; defaults `127.0.0.1` / `8080`. |
| `SHARED_DIR` | Compose host directory mapped to `/root/shared`; default `./shared`. |

## Security and limitations

- The agent runs as root with `NET_ADMIN`. Its code can change firewall rules or read/write mounted workspace files; the kill switch primarily prevents accidental leaks and is not protection against hostile root processes.
- Do not mount the Docker socket or an entire host disk. A persistent `/root` volume contains settings and potentially sensitive credentials. Limit who can access Docker, the NAS share, and backups.
- Image metadata and standard credential locations were checked for the previous publisher's credentials; every deployment must still protect its own keys. Rotate credentials if exposure is suspected.
- The VS Code `internal` gateway uses HTTPS and a loopback-only backend. It uses HTTP Basic authentication when a password is set, or a VS Code connection token otherwise. `external` mode relies on VS Code's connection token and a separately secured gateway.
- Native Claude Code does not require Node.js or Python. They are not included as system runtimes. On the tested Debian base, adding Python 3.11 increased the image by about 50 MB; adding Debian Node.js 18 and npm afterward increased it by about another 323 MB. Node.js 18 is upstream end-of-life; use a supported release in a derived image if needed. VS Code Server downloads its own internal runtime on first use.
- Claude Code and VS Code are third-party software with their own licensing and account terms. This project is not affiliated with or endorsed by Anthropic, Microsoft, or Xray. Enabling VS Code Server or a tunnel accepts the applicable VS Code Server license terms. See [Claude Code legal terms](https://code.claude.com/docs/en/legal-and-compliance) and [VS Code Server](https://code.visualstudio.com/docs/remote/vscode-server/).

## Build and publish

On Linux/WSL, install Go 1.24+, curl, awk, unzip, gzip, tar, and `sha256sum`, then run:

```sh
sh scripts/fetch-assets.sh
docker build -t zfxmnb/claude-secure-enclave:local .
```

The script builds the URI parser and downloads official, version-pinned Xray, Claude Code, and VS Code CLI binaries for the host architecture (`linux/amd64` or `linux/arm64`) by default; pass `PLATFORMS=linux/amd64,linux/arm64` to prepare both for multi-arch Buildx builds. It verifies Xray, Claude Code, VS Code CLI, and Geo data checksums. Geo data uses the current official release. Generated `assets/` files and `.env` are excluded from Git.

GitHub Actions publishes `latest` and the Git tag to Docker Hub when a `v*` tag is pushed, and can also run manually. Configure repository Actions secrets `DOCKER_USERNAME` (`zfxmnb`) and `DOCKER_PASSWORD` (a Docker Hub access token with `read/write/delete` scope, as required by the description-sync action). The workflow is in [.github/workflows/docker-publish.yml](.github/workflows/docker-publish.yml). Review source, dependencies, licenses, and image contents before creating a release tag.
