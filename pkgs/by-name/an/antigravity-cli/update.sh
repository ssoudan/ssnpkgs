#!/usr/bin/env bash

set -euo pipefail

for cmd in awk curl jq nix; do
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
changelogUrl="https://raw.githubusercontent.com/google-antigravity/antigravity-cli/refs/heads/main/CHANGELOG.md"
changelogApiUrl="https://api.github.com/repos/google-antigravity/antigravity-cli/contents/CHANGELOG.md"

fetch_changelog() {
  curl -sSfL --connect-timeout 5 --max-time 15 "$changelogUrl" 2>/dev/null \
    || curl -sSfL --connect-timeout 5 --max-time 15 \
      -H 'Accept: application/vnd.github.raw+json' \
      "$changelogApiUrl" 2>/dev/null
}

print_release_notes() {
  local fromVer=${1%%-*}
  local toVer=${2%%-*}
  fromVer=${fromVer#v}
  toVer=${toVer#v}

  local changelog
  if ! changelog=$(fetch_changelog) || [[ -z "$changelog" ]]; then
    echo "warning: could not fetch release notes" >&2
    return 0
  fi

  local notes
  if notes=$(awk -v from="$fromVer" -v to="$toVer" '
    function cmp_ver(a, b,    pa, pb, na, nb, i, n, va, vb) {
      na = split(a, pa, ".")
      nb = split(b, pb, ".")
      n = (na > nb ? na : nb)
      for (i = 1; i <= n; i++) {
        va = (i <= na ? pa[i] + 0 : 0)
        vb = (i <= nb ? pb[i] + 0 : 0)
        if (va < vb) return -1
        if (va > vb) return 1
      }
      return 0
    }
    BEGIN {
      to_is_ver = (to ~ /^[0-9]+(\.[0-9]+)*$/)
      range_mode = (to_is_ver && from != "" && from ~ /^[0-9]+(\.[0-9]+)*$/ && cmp_ver(from, to) < 0)
      in_section = 0
      has_target = 0
      out_count = 0
    }
    { sub(/\r$/, "") }
    /^#[ \t]+/ {
      in_section = 0
      next
    }
    /^##[ \t]+/ {
      ver = $2
      sub(/^v/, "", ver)
      if (to_is_ver && ver ~ /^[0-9]+(\.[0-9]+)*$/) {
        if (cmp_ver(ver, to) == 0) {
          has_target = 1
        }
        if (range_mode) {
          in_section = (cmp_ver(ver, from) > 0 && cmp_ver(ver, to) <= 0)
        } else {
          in_section = (cmp_ver(ver, to) == 0)
        }
      } else if (!to_is_ver && ver == to) {
        has_target = 1
        in_section = 1
      } else {
        in_section = 0
      }
    }
    in_section {
      lines[++out_count] = $0
    }
    END {
      while (out_count > 0 && lines[out_count] == "") {
        out_count--
      }
      if (!has_target) {
        printf "Release notes for %s are not yet available.\n", to
        if (out_count > 0) {
          printf "\n"
        }
      }
      for (i = 1; i <= out_count; i++) {
        print lines[i]
      }
    }
  ' <<<"$changelog") && [[ -n "$notes" ]]; then
    printf '\n%s\n' "$notes"
  fi
}

targetVersion=${1:-}
if [[ -z "$targetVersion" ]]; then
  targetVersion=$(curl -sSfL "$baseUrl/latest" | tr -d '[:space:]')
fi
if [[ -z "$targetVersion" ]]; then
  echo "error: could not determine target version" >&2
  exit 1
fi

currentVersion=""
currentBuild=""
if [[ -f "$sourcesFile" ]]; then
  currentVersion=$(jq -r '.version // empty' "$sourcesFile" 2>/dev/null || true)
  currentBuild=$(jq -r '(.platforms."x86_64-linux".glibc.url // "") | split("/")[5] // empty' "$sourcesFile" 2>/dev/null || true)
fi

manifest=$(curl -sSfL "$baseUrl/$targetVersion/manifest.json")

declare -A requiredPlatforms=(
  [x86_64-linux.glibc]=linux-x64
  [aarch64-linux.glibc]=linux-arm
  [aarch64-darwin.libSystem]=darwin-arm
)

declare -A optionalPlatforms=(
  [x86_64-linux.musl]=linux-x64-musl
  [aarch64-linux.musl]=linux-arm-musl
)

sources=$(jq -n --arg version "$targetVersion" '{version: $version, platforms: {}}')

add_platform() {
  local platform=$1
  local manifestKey=$2
  local required=$3
  local entry url sha512 hash

  if ! entry=$(jq -e --arg p "$manifestKey" '.platforms[$p]' <<<"$manifest"); then
    if [[ "$required" == "true" ]]; then
      echo "error: required platform '$manifestKey' missing from manifest for $targetVersion" >&2
      exit 1
    fi
    return 0
  fi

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
}

for platform in "${!requiredPlatforms[@]}"; do
  add_platform "$platform" "${requiredPlatforms[$platform]}" true
done

for platform in "${!optionalPlatforms[@]}"; do
  add_platform "$platform" "${optionalPlatforms[$platform]}" false
done

formattedSources=$(jq -S . <<<"$sources")
currentSources=""
if [[ -f "$sourcesFile" ]]; then
  currentSources=$(jq -S . "$sourcesFile" 2>/dev/null || true)
fi

if [[ "$currentSources" == "$formattedSources" ]]; then
  echo "antigravity-cli is up-to-date: ${currentBuild:-$currentVersion}"
  exit 0
fi

newBuild=$(jq -r '(.platforms."x86_64-linux".glibc.url // "") | split("/")[5] // empty' <<<"$formattedSources")

tmpFile=$(mktemp "$sourcesFile.XXXXXX")
trap 'rm -f "$tmpFile"' EXIT
printf '%s\n' "$formattedSources" >"$tmpFile"
chmod 0644 "$tmpFile"
mv "$tmpFile" "$sourcesFile"

if [[ "$currentVersion" == "$targetVersion" && -n "$currentBuild" && -n "$newBuild" ]]; then
  echo "updated antigravity-cli: $currentBuild -> $newBuild"
else
  echo "updated antigravity-cli: ${currentVersion:-<none>} -> $targetVersion"
fi

print_release_notes "$currentVersion" "$targetVersion"
