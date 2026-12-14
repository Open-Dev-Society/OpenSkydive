#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ -d node_modules/chess.js ]] || npm ci --ignore-scripts
export PRACTICE_OUTPUT=../build
if [[ "${1:-}" == "--test" ]]; then export PRACTICE_OUTPUT=../build/test-run; fi
app="$PRACTICE_OUTPUT/Chess Practice.app"
mkdir -p "$app/Contents/MacOS"
key=$({ uname -m; printf '%s\n' "$PRACTICE_OUTPUT"; shasum -a 256 Host.swift board.html game.js build.cjs build.sh package-lock.json ../Sources/{Desktop,Intent,Planner,Providers}.swift; } | shasum -a 256 | cut -d ' ' -f 1)
stamp="$PRACTICE_OUTPUT/.chess-build"
if [[ -f "$stamp" && "$(cat "$stamp")" == "$key" ]] && codesign --verify --deep --strict "$app" 2>/dev/null; then
  echo "Reusing verified $app"
  exit 0
fi
node build.cjs
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.opendevsociety.openskydive.chess</string>
<key>CFBundleName</key><string>Chess Practice</string><key>CFBundleExecutable</key><string>ChessPractice</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
</dict></plist>
PLIST
if [[ "$PRACTICE_OUTPUT" == "../build/test-run" ]]; then
  plutil -replace CFBundleIdentifier -string org.opendevsociety.openskydive.chess.tests "$app/Contents/Info.plist"
fi
if [[ -f ../build/OpenSkydive.app/Contents/Resources/AppIcon.icns ]]; then cp ../build/OpenSkydive.app/Contents/Resources/AppIcon.icns "$app/Contents/Resources/"; fi
xcrun swiftc -j 4 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos26.0" Host.swift ../Sources/{Desktop,Intent,Planner,Providers}.swift -o "$app/Contents/MacOS/ChessPractice"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$key" > "$stamp"
