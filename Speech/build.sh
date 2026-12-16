#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$PWD/build/speech"
mkdir -p "$dir"
version=1.9.6
sha=7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445
if ! test -f "$dir/src.tar.gz" || [[ "$(shasum -a 256 "$dir/src.tar.gz" | cut -d ' ' -f1)" != "$sha" ]]; then
  curl --fail --silent --show-error --location --retry 3 --max-time 180 \
    "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v$version" -o "$dir/src.tar.gz"
fi
[[ "$(shasum -a 256 "$dir/src.tar.gz" | cut -d ' ' -f1)" == "$sha" ]] || { echo "Unexpected whisper.cpp checksum" >&2; exit 1; }
if [[ ! -f "$dir/whisper.cpp-$version/CMakeLists.txt" ]]; then tar -xzf "$dir/src.tar.gz" -C "$dir"; fi
cmake -S Speech -B "$dir/static" -DWHISPER_SOURCE="$dir/whisper.cpp-$version" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0
cmake --build "$dir/static" --target WhisperWorker --config Release --parallel 5
cp "$dir/whisper.cpp-$version/LICENSE" "$dir/static/whisper-LICENSE"
