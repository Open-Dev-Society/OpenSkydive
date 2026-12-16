#!/bin/bash
# Package a clean commit in isolation so a release never replaces the running app.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -m) == arm64 && $(uname -s) == Darwin ]] || { echo "Build on an Apple silicon Mac." >&2; exit 1; }
if [[ ${1:-} == --preview ]]; then
  mode=preview
elif [[ ${1:-} == --notarize ]]; then
  : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
  : "${DEVELOPER_ID:?Set the Developer ID Application identity}"
  mode=notarized
else
  echo "Use --notarize with DEVELOPER_ID and NOTARY_PROFILE, or --preview for an unnotarized build." >&2
  exit 1
fi
commit=$(git rev-parse HEAD)
repo="$PWD"
temp=$(mktemp -d /private/tmp/openskydive-dmg.XXXXXXXX)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/source/build/speech" "$temp/volume" "$repo/build/releases"
git archive "$commit" | tar -xf - -C "$temp/source"
# The speech build verifies the cached archive before extracting it.
if [[ -f build/speech/src.tar.gz ]]; then cp build/speech/src.tar.gz "$temp/source/build/speech/"; fi
cd "$temp/source"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="OpenSkydive-$version-$mode-arm64.dmg"
npm ci --no-audit --no-fund
bash Speech/build.sh
SIGN_IDENTITY=- bash build.sh
app="$temp/volume/OpenSkydive.app"
ditto --noextattr --noqtn build/OpenSkydive.app "$app"
ln -s /Applications "$temp/volume/Applications"
resources="$app/Contents/Resources"
cp LICENSE THIRD_PARTY.md "$resources/"
echo "https://github.com/Open-Dev-Society/OpenSkydive/tree/$commit" > "$resources/SOURCE.txt"
for exe in "$app"/Contents/MacOS/*; do
  lipo -verify_arch arm64 "$exe"
  if otool -L "$exe" | tail -n +2 | grep -Ev '^[[:space:]]+(/(System/Library|usr/lib)/|@rpath/Sparkle.framework/Versions/B/Sparkle[[:space:]])'; then
    echo "Unexpected runtime dependency in $exe" >&2
    exit 1
  fi
done
if [[ $mode == notarized ]]; then
  for bin in agent-desktop agent-desktop-macos-helper WhisperWorker; do
    codesign --force --sign "$DEVELOPER_ID" --options runtime --timestamp "$app/Contents/MacOS/$bin"
  done
  if [[ -d "$app/Contents/Frameworks/Sparkle.framework" ]]; then
    bash Scripts/sign-sparkle.sh "$app/Contents/Frameworks/Sparkle.framework" "$DEVELOPER_ID"
  fi
  codesign --force --sign "$DEVELOPER_ID" --options runtime --timestamp \
    --entitlements Scripts/Release.entitlements "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"
image="$temp/$name"
if diskutil image create from --help >/dev/null 2>&1; then
  diskutil image create from --volumeName OpenSkydive --format UDZO "$temp/volume" "$image"
else
  hdiutil create -volname OpenSkydive -srcfolder "$temp/volume" -format UDZO "$image"
fi
if [[ $mode == notarized ]]; then
  codesign --sign "$DEVELOPER_ID" --timestamp "$image"
  xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$image"
  xcrun stapler validate "$image"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$image"
fi
hdiutil verify "$image"
cd "$repo/build/releases"
mv "$image" "$name"
shasum -a 256 "$name" | tee "$name.sha256"
echo "Built $mode from $commit in $PWD"
