#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output=build
worker=build/speech/static/WhisperWorker
case "${1:-}" in
  --test) output=build/test-run ;;
  --release) output=build/release-build ;;
esac

sparkle_key=${OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY:-}
sparkle_feed=${OPEN_SKYDIVE_SPARKLE_APPCAST:-}
if [[ -n "$sparkle_key" || -n "$sparkle_feed" ]]; then
  python3 - "$sparkle_key" "$sparkle_feed" <<'VALIDATE'
import base64
import binascii
import sys
from urllib.parse import urlsplit

try:
    assert len(base64.b64decode(sys.argv[1], validate=True)) == 32
    url = urlsplit(sys.argv[2])
    assert url.scheme == "https" and url.hostname and not url.username and not url.password
except (AssertionError, ValueError, binascii.Error):
    sys.exit("Sparkle needs a base64 Ed25519 public key and an HTTPS appcast URL.")
VALIDATE
fi
# An unchanged build should not replace the binary macOS already approved.
fingerprint() {
  { printf '%s\n' "$(uname -m)" "${SIGN_IDENTITY:--}" "$output" "$sparkle_key" "$sparkle_feed"
    if [[ -x "$worker" ]]; then shasum -a 256 "$worker" Speech/CMakeLists.txt Speech/build.sh Speech/whisper-worker.cpp; fi
    shasum -a 256 build.sh Info.plist package-lock.json Browser.cjs Speech/*.py Sources/*.swift Notices/* Scripts/{fetch-sparkle,sign-sparkle,setup-caramel,setup-swooplet}.sh
  } | shasum -a 256 | cut -d ' ' -f 1
}
stamp="$output/.openskydive-build"
key=$(fingerprint)
app="$output/OpenSkydive.app"
if [[ "$output" == "build/test-run" ]]; then app="$output/OpenSkydive Tests.app"; fi
contents="$app/Contents"
if [[ -f "$stamp" && "$(cat "$stamp")" == "$key" ]] && codesign --verify --deep --strict "$app" 2>/dev/null; then
  echo "Reusing verified $app"
  exit 0
fi
mkdir -p "$contents"/{MacOS,Resources}
if [[ ! -x node_modules/agent-desktop/bin/agent-desktop || ! -d node_modules/playwright-core ]]; then npm ci; fi
cp Info.plist "$contents/"
sparkle_flags=()
if [[ -n "$sparkle_key" ]]; then
  sparkle_dir=$(bash Scripts/fetch-sparkle.sh)
  framework="$contents/Frameworks/Sparkle.framework"
  mkdir -p "$contents/Frameworks"
  ditto "$sparkle_dir/Sparkle.framework" "$framework"
  cp "$sparkle_dir/LICENSE" "$contents/Resources/Sparkle-LICENSE"
  if [[ "${SIGN_IDENTITY:--}" != - ]]; then
    bash Scripts/sign-sparkle.sh "$framework" "$SIGN_IDENTITY"
  fi
  plutil -insert SUPublicEDKey -string "$sparkle_key" "$contents/Info.plist"
  plutil -insert SUFeedURL -string "$sparkle_feed" "$contents/Info.plist"
  plutil -insert SURequireSignedFeed -bool true "$contents/Info.plist"
  plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$contents/Info.plist"
  plutil -insert SUEnableAutomaticChecks -bool true "$contents/Info.plist"
  plutil -insert SUAutomaticallyUpdate -bool false "$contents/Info.plist"
  sparkle_flags=(-D OPEN_SKYDIVE_SPARKLE -F "$contents/Frameworks" -framework Sparkle
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
elif [[ -d "$contents/Frameworks/Sparkle.framework" ]]; then
  rm -r "$contents/Frameworks/Sparkle.framework"
fi
if [[ "$output" == "build/test-run" ]]; then
  plutil -replace CFBundleIdentifier -string org.opendevsociety.openskydive.tests "$contents/Info.plist"
  plutil -replace CFBundleName -string "OpenSkydive Tests" "$contents/Info.plist"
  plutil -replace CFBundleDisplayName -string "OpenSkydive Tests" "$contents/Info.plist"
fi
mkdir -p "$contents/Resources/node_modules"
cp Browser.cjs "$contents/Resources/"
cp Speech/*.py "$contents/Resources/"
cp Scripts/{setup-caramel,setup-swooplet}.sh "$contents/Resources/"
ditto node_modules/playwright-core "$contents/Resources/node_modules/playwright-core"
cp Notices/* "$contents/Resources/"
for bin in agent-desktop agent-desktop-macos-helper; do
  cp "node_modules/agent-desktop/bin/$bin" "$contents/MacOS/$bin"
  codesign --force --sign - "$contents/MacOS/$bin"
done
if [[ -x "$worker" ]]; then
  cp "$worker" "$contents/MacOS/WhisperWorker"
  cp build/speech/static/whisper-LICENSE "$contents/Resources/"
  codesign --force --sign - "$contents/MacOS/WhisperWorker"
else
  rm -f "$contents/MacOS/WhisperWorker" "$contents/Resources/whisper-LICENSE"
fi
xcrun swiftc -j 4 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos26.0" Sources/*.swift ${sparkle_flags[@]+"${sparkle_flags[@]}"} -o "$contents/MacOS/OpenSkydive"
"$contents/MacOS/OpenSkydive" --icon "$output/AppIcon.iconset"
iconutil -c icns "$output/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$key" > "$stamp"
