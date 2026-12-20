#!/bin/sh
set -eu
image=${1:?image required}
name="enclave-ipv4-smoke-$$"
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT HUP INT TERM
docker run -d --name "$name" \
  --sysctl net.ipv6.conf.all.disable_ipv6=1 \
  --sysctl net.ipv6.conf.default.disable_ipv6=1 \
  -e VSCODE_DISABLED=1 -e MIXED_PROXY_PORT=8888 "$image" >/dev/null
count=0
until docker exec "$name" test -f /run/uri-proxy/ready; do
  count=$((count + 1))
  if [ "$count" -ge 20 ]; then docker logs "$name"; exit 1; fi
  sleep 1
done
docker exec "$name" sh -c '
  for setting in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
    [ "$(cat "$setting")" = 1 ] || exit 1
  done
  if grep -q . /proc/net/if_inet6; then exit 1; fi
  ss -lnt | grep -q ":8888 "
'
