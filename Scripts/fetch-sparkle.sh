#!/bin/bash
# Fetch the pinned framework from its upstream release.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.0
digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
archive="Sparkle-$version.tar.xz"
cache_dir="$PWD/build/sparkle"
mkdir -p "$cache_dir"
cd "$cache_dir"
if [[ ! -f "$archive" ]]; then
  temp=$(mktemp "$cache_dir/.sparkle-download.XXXXXXXX")
  trap 'rm "$temp"' EXIT
  curl --fail --silent --show-error --location --retry 2 \
    "https://github.com/sparkle-project/Sparkle/releases/download/$version/$archive" --output "$temp"
  printf '%s  %s\n' "$digest" "$temp" | shasum -a 256 -c - >&2
  mv "$temp" "$archive"
  trap - EXIT
fi
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c - >&2
# Refresh the tools and framework from the verified archive for release signing.
tar -xf "$archive"
printf '%s\n' "$cache_dir"
