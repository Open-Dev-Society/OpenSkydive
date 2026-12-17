#!/bin/bash
# A branded preview without the optional models in its payload.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -m) == arm64 && $(uname -s) == Darwin ]]
output=${1:-build/releases/OpenSkydive-Compact-Preview-arm64.dmg}
[[ $output == /* ]] || output="$PWD/$output"

if [[ ! -x build/speech/static/WhisperWorker ]]; then bash Speech/build.sh; fi
env -u OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY -u OPEN_SKYDIVE_SPARKLE_APPCAST SIGN_IDENTITY=- bash build.sh --release
work=$(mktemp -d /private/tmp/openskydive-compact.XXXXXXXX)
mountpoint="$work/check"
cleanup() {
  if mount | grep -F " on $mountpoint (" >/dev/null; then
    hdiutil detach "$mountpoint" -quiet || return
  fi
  rm -r "$work"
}
trap cleanup EXIT
mkdir -p "$work/volume" "$mountpoint" "$(dirname "$output")"

app="$work/OpenSkydive.app"
ditto --noextattr --noqtn build/release-build/OpenSkydive.app "$app"
resources="$app/Contents/Resources"
[[ ! -e "$resources/Caramel-2" && ! -e "$resources/Models" ]]
cp LICENSE THIRD_PARTY.md "$resources/"
printf '%s\n' "https://github.com/Open-Dev-Society/OpenSkydive/tree/$(git rev-parse HEAD)" >"$resources/SOURCE.txt"
codesign --force --sign - "$app"

volume="$work/volume"
bash Scripts/package-pkg.sh "$app" "$volume/Install OpenSkydive.pkg"
cp Installer/OptionalVoiceModels.rtf "$volume/Optional Voice Models.rtf"
cp "$resources/AppIcon.icns" "$volume/Volume.icns"
sips -s format png -Z 550 site/public/compare/cursor-parachute.svg --out "$work/Parachute.png" >/dev/null
xcrun swift Installer/OfflineArtwork.swift "$work/Parachute.png" "$volume/Finder Background.png" compact

uvx --python 3.12 --from dmgbuild==1.6.7 dmgbuild -s Installer/OfflineLayout.py \
  -D "payload=$volume" -D edition=compact OpenSkydive "$work/OpenSkydive.dmg"
hdiutil verify "$work/OpenSkydive.dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$mountpoint" "$work/OpenSkydive.dmg" -quiet
cmp "$volume/Install OpenSkydive.pkg" "$mountpoint/Install OpenSkydive.pkg"
cmp "$volume/Optional Voice Models.rtf" "$mountpoint/Optional Voice Models.rtf"
[[ -s "$mountpoint/.DS_Store" && -s "$mountpoint/.background.png" ]]
hdiutil detach "$mountpoint" -quiet
mv "$work/OpenSkydive.dmg" "$output"
(
  cd "$(dirname "$output")"
  shasum -a 256 "$(basename "$output")" | tee "$(basename "$output").sha256"
)
