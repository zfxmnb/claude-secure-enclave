#!/bin/sh
set -eu
umask 077
mkdir -p /run/uri-proxy
rm -f /run/uri-proxy/ready
. /usr/local/bin/enclave-services
# Docker exposes these sysctls as read-only inside the container. Refuse to
# start unless IPv6 is disabled for existing and newly created interfaces.
if [ -d /proc/sys/net/ipv6/conf ]; then
  for setting in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
    [ -f "$setting" ] || continue
    if [ "$(cat "$setting")" != 1 ]; then
      echo 'IPv6 must be disabled at container creation: add --sysctl net.ipv6.conf.all.disable_ipv6=1 --sysctl net.ipv6.conf.default.disable_ipv6=1.' >&2
      exit 2
    fi
  done
fi
timezone=${TZ:-America/Los_Angeles}
case "$timezone" in
  /*|*..*|*[!a-zA-Z0-9_+./-]*) echo 'TZ must be a valid IANA time zone name.' >&2; exit 2 ;;
esac
if [ ! -f "/usr/share/zoneinfo/$timezone" ]; then
  echo 'TZ does not name an installed IANA time zone.' >&2
  exit 2
fi
ln -snf "/usr/share/zoneinfo/$timezone" /etc/localtime
printf '%s\n' "$timezone" > /etc/timezone
export TZ="$timezone"
if [ -n "${ANTHROPIC_AUTH_TOKEN:-}" ] && [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  echo 'Set only one of ANTHROPIC_AUTH_TOKEN and ANTHROPIC_API_KEY.' >&2
  exit 2
fi
if [ -n "${ANTHROPIC_MODEL:-}" ]; then
  export ANTHROPIC_DEFAULT_OPUS_MODEL="${ANTHROPIC_DEFAULT_OPUS_MODEL:-$ANTHROPIC_MODEL}"
  export ANTHROPIC_DEFAULT_SONNET_MODEL="${ANTHROPIC_DEFAULT_SONNET_MODEL:-$ANTHROPIC_MODEL}"
  export ANTHROPIC_DEFAULT_HAIKU_MODEL="${ANTHROPIC_DEFAULT_HAIKU_MODEL:-$ANTHROPIC_MODEL}"
  export CLAUDE_CODE_SUBAGENT_MODEL="${CLAUDE_CODE_SUBAGENT_MODEL:-$ANTHROPIC_MODEL}"
fi
if [ -n "${URI:-}" ]; then echo 'Use PROXY_URI instead of URI.' >&2; exit 2; fi
if [ -z "${PROXY_URI:-}" ]; then
  echo 'PROXY_URI is empty; using Docker default networking.'
  rm -f /run/uri-proxy/xray.json
  start_sshd
  start_mixed_proxy
  start_editors
  touch /run/uri-proxy/ready
  /usr/local/bin/update-geodata > /run/uri-proxy/geodata-update.log 2>&1 &
  exec sleep infinity
fi

# Only the proxy server hostname is resolved before the firewall is enabled.
/usr/local/bin/uri-parser generate
/usr/local/bin/xray run -test -config /run/uri-proxy/xray.json
read -r server port < /run/uri-proxy/endpoint

iptables -P OUTPUT DROP
if [ -d /proc/sys/net/ipv6/conf ]; then ip6tables -P OUTPUT DROP; fi
iptables -A OUTPUT -d 127.0.0.11/32 -j REJECT
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -o sb-tun -j ACCEPT
iptables -A OUTPUT -d "$server" -p tcp --dport "$port" -j ACCEPT
iptables -A OUTPUT -d "$server" -p udp --dport "$port" -j ACCEPT
if [ -f /run/uri-proxy/bypass-enabled ]; then
  iptables -A OUTPUT -m mark --mark 254 -j ACCEPT
  ip rule add priority 99 fwmark 254 lookup main
fi

# Xray's marked outbound sockets use the bridge, all other new external
# connections use the TUN table. Connected LAN routes remain for replies.
ip rule add priority 100 fwmark 255 lookup main
ip rule add priority 101 lookup main suppress_prefixlength 0
ip rule add priority 102 lookup 2022

start_proxy() {
  /usr/local/bin/xray run -config /run/uri-proxy/xray.json >> /run/uri-proxy/xray.log 2>&1 &
  proxy_pid=$!
  count=0
  while ! ip link show sb-tun >/dev/null 2>&1; do
    kill -0 "$proxy_pid" 2>/dev/null || { wait "$proxy_pid" || true; return 1; }
    count=$((count + 1)); [ "$count" -lt 30 ] || { kill "$proxy_pid" || true; return 1; }
    sleep 1
  done
  if [ -d /proc/sys/net/ipv6/conf ] && [ "$(cat /proc/sys/net/ipv6/conf/sb-tun/disable_ipv6)" != 1 ]; then
    echo 'IPv6 must remain disabled on sb-tun.' >&2; return 1
  fi
  ip addr add 172.30.254.1/30 dev sb-tun || return 1
  ip link set sb-tun up || return 1
  ip route replace default dev sb-tun table 2022 || return 1
  kill -0 "$proxy_pid"
}
stop_proxy() { kill "$proxy_pid" 2>/dev/null || true; wait "$proxy_pid" 2>/dev/null || true; }

start_proxy
printf 'nameserver 1.1.1.1\noptions timeout:10 attempts:2\n' > /etc/resolv.conf
kill -0 "$proxy_pid"
echo 'Xray routing enabled; direct outbound traffic is blocked.'
start_sshd
start_mixed_proxy
start_editors
touch /run/uri-proxy/ready

# Downloads happen in the background over the active routing configuration.
# The updater signals only after validating and atomically switching both files.
reload_requested=0
trap 'reload_requested=1' USR1
trap '[ -z "${updater_pid:-}" ] || kill "$updater_pid" 2>/dev/null || true; stop_proxy; exit 0' TERM INT
/usr/local/bin/update-geodata reload "$$" "$proxy_pid" > /run/uri-proxy/geodata-update.log 2>&1 &
updater_pid=$!
while :; do
  set +e
  wait "$proxy_pid"
  status=$?
  set -e
  if [ "$reload_requested" -ne 1 ]; then exit "$status"; fi
  reload_requested=0
  rm -f /run/uri-proxy/ready
  stop_proxy
  if start_proxy; then
    echo 'Xray restarted with updated GeoSite and GeoIP data.'
    previous=$(cat /run/uri-proxy/geodata-previous)
    case "$previous" in /usr/local/share/xray-versions/*) rm -rf "$previous" ;; esac
  else
    echo 'Updated data failed to start; restoring previous data.' >&2
    stop_proxy
    previous=$(cat /run/uri-proxy/geodata-previous)
    ln -s "$previous" /usr/local/share/xray-current.rollback
    mv -Tf /usr/local/share/xray-current.rollback /usr/local/share/xray-current
    start_proxy || exit 1
  fi
  touch /run/uri-proxy/ready
done
