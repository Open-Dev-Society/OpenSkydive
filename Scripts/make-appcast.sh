#!/bin/bash
# Produce a signed feed from the macOS update archives in a release directory.
set -euo pipefail
: "${SPARKLE_DOWNLOAD_PREFIX:?Set the HTTPS download URL prefix for the files in the archive directory}"
: "${OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY:?Set the public key used to build the released app}"
archives=${1:?Pass the directory containing the release ZIP or DMG}
[[ $SPARKLE_DOWNLOAD_PREFIX == https://* && -d "$archives" ]]
archives=$(cd "$archives" && pwd)
cd "$(dirname "$0")/.."
sparkle=$(bash Scripts/fetch-sparkle.sh)
account=${SPARKLE_KEYCHAIN_ACCOUNT:-OpenSkydive}
public_key=$("$sparkle/bin/generate_keys" --account "$account" -p)
[[ $public_key == "$OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY" ]] || {
  echo "The Keychain public key does not match the released app." >&2
  exit 1
}
"$sparkle/bin/generate_appcast" --account "$account" \
  --download-url-prefix "$SPARKLE_DOWNLOAD_PREFIX" "$archives"
test -f "$archives/appcast.xml"
