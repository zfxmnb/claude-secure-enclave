#!/bin/sh

start_sshd() {
  case "${SSH_ENABLED:-0}" in
    0|false|'') return 0 ;;
    1|true) ;;
    *) echo 'SSH_ENABLED must be 0 or 1.' >&2; return 1 ;;
  esac
  [ -n "${SSH_AUTHORIZED_KEY:-}" ] || { echo 'SSH_AUTHORIZED_KEY is required when SSH_ENABLED=1.' >&2; return 1; }
  install -d -m 0700 /root/.ssh /root/.ssh/enclave-hostkeys
  install -d -m 0755 /run/sshd
  if [ ! -s /root/.ssh/enclave-hostkeys/ssh_host_ed25519_key ]; then
    ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/enclave-hostkeys/ssh_host_ed25519_key
  fi
  printf '%s\n' "$SSH_AUTHORIZED_KEY" > /run/uri-proxy/authorized_keys
  chmod 0600 /run/uri-proxy/authorized_keys
  ssh-keygen -lf /run/uri-proxy/authorized_keys >/dev/null || { echo 'Invalid SSH_AUTHORIZED_KEY.' >&2; return 1; }
  : > /run/uri-proxy/ssh-env.sh
  chmod 0600 /run/uri-proxy/ssh-env.sh
  for name in TZ LANG PROXY_URI PROXY_BYPASS_DOMAINS PROXY_BYPASS_CIDRS ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY ANTHROPIC_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_CODE_SUBAGENT_MODEL CLAUDE_CODE_EFFORT_LEVEL CLAUDE_CODE_AUTO_COMPACT_WINDOW; do
    value=$(printenv "$name" || true)
    [ -n "$value" ] || continue
    case "$value" in *'
'*) echo "Newline is not supported in $name." >&2; return 1 ;; esac
    escaped=$(printf '%s' "$value" | sed "s/'/'\\\\''/g")
    printf "export %s='%s'\n" "$name" "$escaped" >> /run/uri-proxy/ssh-env.sh
  done
  /usr/sbin/sshd -t -f /etc/enclave/sshd_config
  /usr/sbin/sshd -D -e -f /etc/enclave/sshd_config > /run/uri-proxy/sshd.log 2>&1 &
  sshd_pid=$!
  sleep 1
  kill -0 "$sshd_pid" 2>/dev/null || { echo 'sshd failed to start.' >&2; return 1; }
  echo 'SSH enabled with public-key authentication.'
}

start_editors() {
  [ "${DISABLE_EDITORS:-0}" != 1 ] || return 0
  case "${VSCODE_WEB_MODE:-off}" in
    off|'') ;;
    external)
      /usr/local/bin/code serve-web --host 0.0.0.0 --port 8080 --default-folder /root/shared --accept-server-license-terms > /run/uri-proxy/vscode-web.log 2>&1 &
      ;;
    internal)
      [ -n "${VSCODE_PASSWORD:-}" ] || { echo 'VSCODE_PASSWORD is required for internal web mode.' >&2; return 1; }
      case "$VSCODE_PASSWORD" in *'
'*|*''*) echo 'VSCODE_PASSWORD must be a single line.' >&2; return 1 ;; esac
      [ "$(printf %s "$VSCODE_PASSWORD" | wc -c)" -le 256 ] || { echo 'VSCODE_PASSWORD exceeds 256 bytes.' >&2; return 1; }
      install -d -m 0700 /root/.config/enclave
      install -d -m 0755 /run/vscode-gateway
      if [ ! -s /root/.config/enclave/tls.key ] || [ ! -s /root/.config/enclave/tls.crt ]; then
        openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj '/CN=claude-secure-enclave' -keyout /root/.config/enclave/tls.key -out /root/.config/enclave/tls.crt >/dev/null 2>&1
        chmod 0600 /root/.config/enclave/tls.key
      fi
      hash=$(printf '%s\n' "$VSCODE_PASSWORD" | openssl passwd -apr1 -stdin)
      printf 'vscode:%s\n' "$hash" > /run/vscode-gateway/htpasswd
      chmod 0644 /run/vscode-gateway/htpasswd
      nginx -t -c /etc/enclave/nginx.conf >/dev/null 2>&1
      /usr/local/bin/code serve-web --host 127.0.0.1 --port 8081 --without-connection-token --default-folder /root/shared --accept-server-license-terms > /run/uri-proxy/vscode-web.log 2>&1 &
      nginx -c /etc/enclave/nginx.conf -g 'daemon off;' > /run/uri-proxy/nginx.log 2>&1 &
      echo 'VS Code HTTPS gateway enabled; username: vscode.'
      ;;
    *) echo 'VSCODE_WEB_MODE must be off, internal or external.' >&2; return 1 ;;
  esac
  if [ "${VSCODE_TUNNEL_ENABLED:-0}" = 1 ]; then
    /usr/local/bin/code tunnel --name "${VSCODE_TUNNEL_NAME:-debian-claude}" --accept-server-license-terms > /run/uri-proxy/vscode-tunnel.log 2>&1 &
  fi
}
