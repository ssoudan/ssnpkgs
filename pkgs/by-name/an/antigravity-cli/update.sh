#!/usr/bin/env bash

set -euo pipefail

for cmd in curl jq nix; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "error: required command '$cmd' not found on PATH (try running inside 'nix develop')" >&2
    exit 1
  fi
done

scriptDir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ -w "$scriptDir" ]]; then
  sourcesFile="$scriptDir/sources.json"
else
  sourcesFile="pkgs/by-name/an/antigravity-cli/sources.json"
fi

baseUrl="https://storage.googleapis.com/antigravity-public/antigravity-cli"

targetVersion=${1:-}
if [[ -z "$targetVersion" ]]; then
  targetVersion=$(curl -sSfL "$baseUrl/latest" | tr -d '[:space:]')
fi
if [[ -z "$targetVersion" ]]; then
  echo "error: could not determine target version" >&2
  exit 1
fi

currentVersion=$(jq -r '.version // empty' "$sourcesFile" 2>/dev/null || true)
if [[ "$currentVersion" == "$targetVersion" ]]; then
  echo "antigravity-cli is up-to-date: $currentVersion"
  exit 0
fi

manifest=$(curl -sSfL "$baseUrl/$targetVersion/manifest.json")

declare -A platforms=(
  [x86_64-linux.glibc]=linux-x64
  [x86_64-linux.musl]=linux-x64-musl
  [aarch64-linux.glibc]=linux-arm
  [aarch64-linux.musl]=linux-arm-musl
  [aarch64-darwin.libSystem]=darwin-arm
)

sources=$(jq -n --arg version "$targetVersion" '{version: $version, platforms: {}}')

for platform in "${!platforms[@]}"; do
  entry=$(jq -e --arg p "${platforms[$platform]}" '.platforms[$p]' <<<"$manifest")
  url=$(jq -er '.url' <<<"$entry")
  sha512=$(jq -er '.sha512' <<<"$entry")
  hash=$(nix --extra-experimental-features nix-command hash convert \
    --hash-algo sha512 --to sri "$sha512")
  sources=$(jq \
    --arg system "${platform%.*}" \
    --arg libc "${platform#*.}" \
    --arg url "$url" \
    --arg hash "$hash" \
    '.platforms[$system][$libc] = {url: $url, hash: $hash}' <<<"$sources")
done

tmpFile=$(mktemp "$sourcesFile.XXXXXX")
trap 'rm -f "$tmpFile"' EXIT
jq -S . <<<"$sources" >"$tmpFile"
chmod 0644 "$tmpFile"
mv "$tmpFile" "$sourcesFile"

echo "updated antigravity-cli: ${currentVersion:-<none>} -> $targetVersion"
