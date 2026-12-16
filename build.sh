#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output=build
worker=build/speech/static/WhisperWorker
if [[ "${1:-}" == "--test" ]]; then output=build/test-run; fi
# An unchanged build should not replace the binary macOS already approved.
fingerprint() {
  { printf '%s\n' "$(uname -m)" "${SIGN_IDENTITY:--}" "$output"
    if [[ -x "$worker" ]]; then shasum -a 256 "$worker" Speech/*; fi
    shasum -a 256 build.sh Info.plist package-lock.json Browser.cjs Sources/*.swift Notices/*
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
if [[ "$output" == "build/test-run" ]]; then
  plutil -replace CFBundleIdentifier -string org.opendevsociety.openskydive.tests "$contents/Info.plist"
  plutil -replace CFBundleName -string "OpenSkydive Tests" "$contents/Info.plist"
  plutil -replace CFBundleDisplayName -string "OpenSkydive Tests" "$contents/Info.plist"
fi
mkdir -p "$contents/Resources/node_modules"
cp Browser.cjs "$contents/Resources/"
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
xcrun swiftc -j 4 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos26.0" Sources/*.swift -o "$contents/MacOS/OpenSkydive"
"$contents/MacOS/OpenSkydive" --icon "$output/AppIcon.iconset"
iconutil -c icns "$output/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$key" > "$stamp"
