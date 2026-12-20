# Claude Secure Enclave

A reusable container environment for running AI coding agents with a consistent set of tools, network controls, and persistent workspace storage. It is intended as a practical **golden environment** for agent work: Debian, Claude Code, Xray, SSH, and an optional password-protected VS Code web interface are configured together.

This is a Docker container, not a virtual machine or a security boundary against a malicious root process. Review the [security limitations](#security-and-limitations) before granting an agent access to sensitive files or credentials.

**Image:** `zfxmnb/claude-secure-enclave:latest` · **Architectures:** `linux/amd64`, `linux/arm64` · [中文说明](README.zh-CN.md)

## Quick start

On Linux, create a workspace and set a web password in your shell:

```sh
mkdir -p "$HOME/agent-workspace"
export VSCODE_PASSWORD='replace-with-a-strong-password'

docker run -d --name claude-secure-enclave --restart unless-stopped \
  --cap-add NET_ADMIN --device /dev/net/tun \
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

Domain rules are comma-separated and accept a domain suffix, `domain:`, `full:`, `geosite:`, `keyword:`, or `regexp:`. Regex rules cannot contain commas. IP rules accept IP addresses, CIDRs, and `geoip:` categories. The standard GeoSite dataset includes `geosite:cn` and other common categories; expanded-only categories are not included. GeoIP uses the full dataset.

Domain rules rely on recognizable HTTP/TLS/QUIC metadata; encrypted or absent domain information and direct IP connections may not match. Docker/LAN connected subnets are not guaranteed to follow GeoIP bypass rules. DNS uses DoH through the proxy, so new DNS lookups can fail during an outage even for bypassed domains. Before the firewall is enabled, the proxy server hostname is resolved using Docker's default DNS. Rule data is checked in the background at every container start; failed downloads retain the previous data. Changed, validated data briefly reloads Xray.

```sh
docker exec claude-secure-enclave cat /run/uri-proxy/geodata-update.log
```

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
| `SSH_ENABLED` | `1` enables SSH; default `0`. |
| `SSH_AUTHORIZED_KEY` | Required SSH client public key when SSH is enabled. Never put a private key here. |
| `VSCODE_WEB_MODE` | `off` (image default), `internal` (HTTPS with password or connection token), or `external` (token-protected HTTP backend for an existing reverse proxy). Do not expose `external` mode directly. |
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
