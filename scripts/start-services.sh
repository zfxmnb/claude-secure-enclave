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

start_mixed_proxy() {
  if [ -n "${MIXED_PROXY_PORT:-}" ] && [ -n "${HTTP_PROXY_PORT:-}" ] && [ "$MIXED_PROXY_PORT" != "$HTTP_PROXY_PORT" ]; then
    echo 'MIXED_PROXY_PORT and HTTP_PROXY_PORT must match when both are set.' >&2; return 1
  fi
  mixed_port=${MIXED_PROXY_PORT:-${HTTP_PROXY_PORT:-}}
  [ -n "$mixed_port" ] || return 0
  case "$mixed_port" in
    *[!0-9]*|0*) echo 'MIXED_PROXY_PORT (or HTTP_PROXY_PORT) must be a decimal port between 1 and 65535, without leading zeroes.' >&2; return 1 ;;
  esac
  [ "${#mixed_port}" -le 5 ] && [ "$mixed_port" -le 65535 ] || { echo 'MIXED_PROXY_PORT (or HTTP_PROXY_PORT) must be between 1 and 65535.' >&2; return 1; }
  cat > /run/uri-proxy/mixed-proxy.json <<EOF
{"log":{"loglevel":"warning"},"inbounds":[{"listen":"0.0.0.0","port":$mixed_port,"protocol":"socks","settings":{"auth":"noauth","udp":false}}],"outbounds":[{"protocol":"freedom"}]}
EOF
  /usr/local/bin/xray run -test -config /run/uri-proxy/mixed-proxy.json >/dev/null || return 1
  /usr/local/bin/xray run -config /run/uri-proxy/mixed-proxy.json > /run/uri-proxy/mixed-proxy.log 2>&1 &
  mixed_proxy_pid=$!
  sleep 1
  kill -0 "$mixed_proxy_pid" 2>/dev/null || { echo 'Mixed proxy failed to start; see /run/uri-proxy/mixed-proxy.log.' >&2; return 1; }
  echo "HTTP/SOCKS proxy enabled on port $mixed_port (no authentication; TCP only)."
}

start_editors() {
  case "${VSCODE_DISABLED:-0}" in
    1|true) echo 'VS Code web and tunnel services disabled.'; return 0 ;;
    0|false|'') ;;
    *) echo 'VSCODE_DISABLED must be 0 or 1.' >&2; return 1 ;;
  esac
  [ "${DISABLE_EDITORS:-0}" != 1 ] || return 0
  case "${VSCODE_WEB_MODE:-off}" in
    off|'') ;;
    external)
      /usr/local/bin/code serve-web --host 0.0.0.0 --port 8080 --default-folder /root/shared --accept-server-license-terms > /run/uri-proxy/vscode-web.log 2>&1 &
      ;;
    internal)
      install -d -m 0700 /root/.config/enclave
      install -d -m 0755 /run/vscode-gateway
      if [ ! -s /root/.config/enclave/tls.key ] || [ ! -s /root/.config/enclave/tls.crt ]; then
        openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj '/CN=claude-secure-enclave' -keyout /root/.config/enclave/tls.key -out /root/.config/enclave/tls.crt >/dev/null 2>&1
        chmod 0600 /root/.config/enclave/tls.key
      fi
      if [ -n "${VSCODE_PASSWORD:-}" ]; then
        case "$VSCODE_PASSWORD" in *'
'*|*"$(printf '\r')"*) echo 'VSCODE_PASSWORD must be a single line.' >&2; return 1 ;; esac
        [ "$(printf %s "$VSCODE_PASSWORD" | wc -c)" -le 256 ] || { echo 'VSCODE_PASSWORD exceeds 256 bytes.' >&2; return 1; }
        hash=$(printf '%s\n' "$VSCODE_PASSWORD" | openssl passwd -apr1 -stdin)
        printf 'vscode:%s\n' "$hash" > /run/vscode-gateway/htpasswd
        chmod 0644 /run/vscode-gateway/htpasswd
        printf 'auth_basic "VS Code";\nauth_basic_user_file /run/vscode-gateway/htpasswd;\n' > /run/vscode-gateway/auth.conf
        set -- --without-connection-token
        echo 'VS Code HTTPS gateway enabled; username: vscode.'
      else
        token_file=/root/.config/enclave/vscode-connection-token
        if [ -n "${VSCODE_CONNECTION_TOKEN:-}" ]; then
          case "$VSCODE_CONNECTION_TOKEN" in *[!A-Za-z0-9-]*) echo 'VSCODE_CONNECTION_TOKEN must contain only letters, numbers or -.' >&2; return 1 ;; esac
          [ "${#VSCODE_CONNECTION_TOKEN}" -ge 32 ] || { echo 'VSCODE_CONNECTION_TOKEN must contain at least 32 characters.' >&2; return 1; }
          printf '%s' "$VSCODE_CONNECTION_TOKEN" > "$token_file.next"
          chmod 0600 "$token_file.next"
          mv -f "$token_file.next" "$token_file"
        elif [ ! -s "$token_file" ]; then
          random_token=$(openssl rand -hex 32) || return 1
          random_token=$(printf '%s' "$random_token" | tr -d '\r\n')
          [ "${#random_token}" -eq 64 ] || { echo 'Could not generate a connection token.' >&2; return 1; }
          (umask 077; printf '%s' "$random_token" > "$token_file")
        fi
        printf 'auth_basic off;\n' > /run/vscode-gateway/auth.conf
        set -- --connection-token-file "$token_file"
        echo 'VS Code HTTPS gateway enabled with a connection token; read /root/.config/enclave/vscode-connection-token to connect.'
      fi
      nginx -t -c /etc/enclave/nginx.conf >/dev/null 2>&1
      /usr/local/bin/code serve-web --host 127.0.0.1 --port 8081 "$@" --default-folder /root/shared --accept-server-license-terms > /run/uri-proxy/vscode-web.log 2>&1 &
      nginx -c /etc/enclave/nginx.conf -g 'daemon off;' > /run/uri-proxy/nginx.log 2>&1 &
      ;;
    *) echo 'VSCODE_WEB_MODE must be off, internal or external.' >&2; return 1 ;;
  esac
  if [ "${VSCODE_TUNNEL_ENABLED:-0}" = 1 ]; then
    /usr/local/bin/code tunnel --name "${VSCODE_TUNNEL_NAME:-debian-claude}" --accept-server-license-terms > /run/uri-proxy/vscode-tunnel.log 2>&1 &
  fi
}
