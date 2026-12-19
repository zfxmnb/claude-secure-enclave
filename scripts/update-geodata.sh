#!/bin/sh
set -eu
umask 077

asset_link=/usr/local/share/xray-current
versions=/usr/local/share/xray-versions
mkdir -p "$versions"
stage=$(mktemp -d "$versions/update.XXXXXXXX")
committed=0
cleanup() { [ "$committed" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM

base=https://github.com/XTLS/Xray-rules-dat/releases/latest/download
fetch() {
  src=$1 dest=$2
  curl -fsSL --connect-timeout 20 --max-time 180 --retry 1 -o "$stage/$src.gz" "$base/$src.gz"
  curl -fsSL --connect-timeout 20 --max-time 60 --retry 1 -o "$stage/$src.sha256sum" "$base/$src.sha256sum"
  gzip -dc "$stage/$src.gz" > "$stage/$src"
  (cd "$stage" && sha256sum -c "$src.sha256sum")
  if [ "$src" != "$dest" ]; then mv "$stage/$src" "$stage/$dest"; fi
  rm -f "$stage/$src.gz" "$stage/$src.sha256sum"
}

echo 'Checking Xray GeoSite and GeoIP updates.'
fetch geosite.dat geosite.dat
fetch geoip-full.dat geoip.dat

# Verify both categories and every category in the active configuration.
XRAY_LOCATION_ASSET="$stage" PROXY_BYPASS_DOMAINS=geosite:cn PROXY_BYPASS_CIDRS=geoip:cn /usr/local/bin/uri-parser validate-bypass
if [ -f /run/uri-proxy/xray.json ]; then
  XRAY_LOCATION_ASSET="$stage" /usr/local/bin/xray run -test -config /run/uri-proxy/xray.json
fi
if cmp -s "$stage/geosite.dat" "$asset_link/geosite.dat" && cmp -s "$stage/geoip.dat" "$asset_link/geoip.dat"; then
  echo 'GeoSite and GeoIP data are already current.'
  exit 0
fi

previous=$(readlink "$asset_link")
printf '%s\n' "$previous" > /run/uri-proxy/geodata-previous
rm -f "$asset_link.next"
ln -s "$stage" "$asset_link.next"
mv -Tf "$asset_link.next" "$asset_link"
committed=1
echo 'GeoSite and GeoIP data updated and validated.'
if [ "${1:-}" = reload ]; then
  kill -USR1 "$2"
  # Also terminate the old process so the supervisor's wait cannot miss a
  # signal delivered immediately before it starts waiting.
  kill "$3" 2>/dev/null || true
else
  case "$previous" in "$versions"/*) rm -rf "$previous" ;; esac
fi
