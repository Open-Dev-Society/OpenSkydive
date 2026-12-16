#!/bin/bash
set -euo pipefail
framework=$1
identity=$2
version="$framework/Versions/B"
for entry in Autoupdate Updater.app XPCServices/Downloader.xpc XPCServices/Installer.xpc; do
  codesign --force --sign "$identity" --timestamp --options runtime \
    --preserve-metadata=entitlements "$version/$entry"
done
codesign --force --sign "$identity" --timestamp --options runtime "$framework"
codesign --verify --deep --strict "$framework"
