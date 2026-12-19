#!/bin/sh
# Run on Linux/WSL with Go, curl, unzip, gzip, tar and sha256sum installed.
set -eu
cd "$(dirname "$0")/.."
mkdir -p assets
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

XRAY_VERSION=${XRAY_VERSION:-26.11.9}
CLAUDE_VERSION=${CLAUDE_VERSION:-2.1.352}
VSCODE_VERSION=${VSCODE_VERSION:-1.151.1}
VSCODE_CLI_SHA256=${VSCODE_CLI_SHA256:-9075cc1ba549e4695562ffadf3ec2fe0ad5551bd8618b6034cb726666f43a724}

GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go -C src build -trimpath -o ../assets/uri-parser .

base="https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/Xray-linux-64.zip"
curl -fsSL --retry 2 "$base" -o "$tmp/xray.zip"
curl -fsSL --retry 2 "$base.dgst" -o "$tmp/xray.dgst"
hash=$(awk '$1=="SHA2-256=" {print $2}' "$tmp/xray.dgst")
[ -n "$hash" ] && echo "$hash  $tmp/xray.zip" | sha256sum -c -
unzip -p "$tmp/xray.zip" xray > assets/xray

geo=https://github.com/XTLS/Xray-rules-dat/releases/latest/download
fetch_geo() {
  src=$1 dest=$2
  curl -fsSL --retry 2 "$geo/$src.gz" -o "$tmp/$src.gz"
  curl -fsSL --retry 2 "$geo/$src.sha256sum" -o "$tmp/$src.sha256sum"
  gzip -dc "$tmp/$src.gz" > "$tmp/$src"
  (cd "$tmp" && sha256sum -c "$src.sha256sum")
  mv "$tmp/$src" "assets/$dest"
}
fetch_geo geosite.dat geosite.dat
fetch_geo geoip-full.dat geoip.dat

curl -fsSL --retry 2 'https://claude.ai/install.sh' -o "$tmp/claude-install.sh"
mkdir -p "$tmp/claude-home"
HOME="$tmp/claude-home" bash "$tmp/claude-install.sh" "$CLAUDE_VERSION"
cp -L "$tmp/claude-home/.local/bin/claude" assets/claude

curl -fsSL --retry 2 "https://update.code.visualstudio.com/$VSCODE_VERSION/cli-linux-x64/stable" -o "$tmp/vscode.tar.gz"
echo "$VSCODE_CLI_SHA256  $tmp/vscode.tar.gz" | sha256sum -c -
tar -xzf "$tmp/vscode.tar.gz" -C "$tmp" code
cp "$tmp/code" assets/code
chmod 0755 assets/xray assets/uri-parser assets/claude assets/code
echo 'Assets prepared for linux/amd64.'
