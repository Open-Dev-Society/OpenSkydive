#!/bin/bash
# Optional interactive test. Requires an unlocked Mac with accessibility enabled for the test runner.
set -euo pipefail
cd "$(dirname "$0")/.."
out=build/interaction-check
form="$out/InteractionCheck.app/Contents"
mkdir -p "$form/MacOS"
cp Tests/Interaction/Info.plist "$form/"
cp Tests/Interaction/loop.py "$out/"
swiftc Tests/Interaction/Form.swift -o "$form/MacOS/InteractionCheck"
sources=()
for f in Sources/*.swift; do
  if [[ "$f" != "Sources/App.swift" ]]; then sources+=("$f"); fi
done
xcrun swiftc -j 4 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos26.0" Tests/Interaction/LoopCheck.swift Tests/Interaction/WebTyping.swift "${sources[@]}" -o "$out/LoopCheck"
if [[ "${1:-}" == "--web-typing" ]]; then exec "$out/LoopCheck" --web-typing; fi
"$out/LoopCheck" --notch-only
if [[ "${1:-}" != "--notch-only" ]]; then python3 "$out/loop.py"; fi
