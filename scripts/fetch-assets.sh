#!/bin/sh
# Run on Linux/WSL with Go, curl, awk, unzip, gzip, tar and sha256sum installed.
# Set PLATFORMS (e.g. PLATFORMS=linux/amd64,linux/arm64) or pass architectures as arguments;
# defaults to the current host architecture.
set -eu
cd "$(dirname "$0")/.."
mkdir -p assets
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

XRAY_VERSION=${XRAY_VERSION:-26.11.9}
CLAUDE_VERSION=${CLAUDE_VERSION:-2.1.352}
VSCODE_VERSION=${VSCODE_VERSION:-1.151.1}
VSCODE_CLI_SHA256_AMD64=${VSCODE_CLI_SHA256_AMD64:-${VSCODE_CLI_SHA256:-9075cc1ba549e4695562ffadf3ec2fe0ad5551bd8618b6034cb726666f43a724}}
VSCODE_CLI_SHA256_ARM64=${VSCODE_CLI_SHA256_ARM64:-a027b2539b19f4d4c1f63a18a0837e4b1b86011abbcbee1ee0a1779042c5dc2b}

detect_host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) printf 'amd64\n' ;;
    arm64|aarch64) printf 'arm64\n' ;;
    *) echo "Unsupported host architecture: $(uname -m). Set PLATFORMS=linux/amd64,linux/arm64." >&2; exit 1 ;;
  esac
}

if [ "$#" -gt 0 ]; then
  raw_platforms=$*
else
  raw_platforms=${PLATFORMS:-}
fi
if [ -z "$raw_platforms" ]; then
  raw_platforms=$(detect_host_arch)
fi

arches=''
for item in $(printf '%s\n' "$raw_platforms" | tr ',;' '  '); do
  arch=${item#linux/}
  case "$arch" in
    amd64|x86_64|x64) arch=amd64 ;;
    arm64|aarch64) arch=arm64 ;;
    *) echo "Unsupported target platform: $item (supported: linux/amd64, linux/arm64)" >&2; exit 1 ;;
  esac
  case " $arches " in
    *" $arch "*) ;;
    *) arches="${arches:+$arches }$arch" ;;
  esac
done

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

claude_base="https://downloads.claude.ai/claude-code-releases/$CLAUDE_VERSION"
curl -fsSL --retry 2 "$claude_base/manifest.json" -o "$tmp/claude-manifest.json"

extract_claude_checksum() {
  platform=$1
  tr -d '\n\r\t ' < "$tmp/claude-manifest.json" |
    sed -n "s/.*\"$platform\":{[^{}]*\"checksum\":\"\([0-9a-f]\{64\}\)\".*/\1/p"
}

for arch in $arches; do
  mkdir -p "assets/$arch"
  case "$arch" in
    amd64)
      xray_pkg=Xray-linux-64.zip
      claude_platform=linux-x64
      vscode_platform=cli-linux-x64
      vscode_sha256=$VSCODE_CLI_SHA256_AMD64
      ;;
    arm64)
      xray_pkg=Xray-linux-arm64-v8a.zip
      claude_platform=linux-arm64
      vscode_platform=cli-linux-arm64
      vscode_sha256=$VSCODE_CLI_SHA256_ARM64
      ;;
  esac

  GOOS=linux GOARCH="$arch" CGO_ENABLED=0 go -C src build -trimpath -o "../assets/$arch/uri-parser" .

  base="https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/${xray_pkg}"
  curl -fsSL --retry 2 "$base" -o "$tmp/xray-$arch.zip"
  curl -fsSL --retry 2 "$base.dgst" -o "$tmp/xray-$arch.dgst"
  hash=$(awk '$1=="SHA2-256=" {print $2}' "$tmp/xray-$arch.dgst")
  [ -n "$hash" ] && echo "$hash  $tmp/xray-$arch.zip" | sha256sum -c -
  unzip -p "$tmp/xray-$arch.zip" xray > "assets/$arch/xray"

  claude_sha256=$(extract_claude_checksum "$claude_platform")
  [ -n "$claude_sha256" ] || { echo "Claude Code checksum not found for $claude_platform ($CLAUDE_VERSION)" >&2; exit 1; }
  curl -fsSL --retry 2 "$claude_base/$claude_platform/claude" -o "$tmp/claude-$arch"
  echo "$claude_sha256  $tmp/claude-$arch" | sha256sum -c -
  mv "$tmp/claude-$arch" "assets/$arch/claude"

  curl -fsSL --retry 2 "https://update.code.visualstudio.com/$VSCODE_VERSION/$vscode_platform/stable" -o "$tmp/vscode-$arch.tar.gz"
  echo "$vscode_sha256  $tmp/vscode-$arch.tar.gz" | sha256sum -c -
  tar -xzf "$tmp/vscode-$arch.tar.gz" -C "$tmp" code
  mv "$tmp/code" "assets/$arch/code"

  chmod 0755 "assets/$arch/xray" "assets/$arch/uri-parser" "assets/$arch/claude" "assets/$arch/code"
  echo "Assets prepared for linux/$arch."
done
