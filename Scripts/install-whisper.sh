#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$HOME/Library/Application Support/OpenSkydive/Models"
file=ggml-large-v3-turbo-q5_0.bin
sha=394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2
mkdir -p "$dir"
verify() { [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d ' ' -f1)" == "$sha" ]]; }
if ! verify "$dir/$file"; then
  temp=$(mktemp "$dir/.whisper-XXXXXXXX")
  trap 'rm -f "$temp"' EXIT
  curl --fail --silent --show-error --location --retry 3 --max-time 900 \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$file" -o "$temp"
  verify "$temp" || { echo "Unexpected Whisper model checksum" >&2; exit 1; }
  mv "$temp" "$dir/$file"
fi
echo "Verified local Whisper large-v3-turbo model"
bash Speech/build.sh
bash build.sh
echo "Quit OpenSkydive and reopen build/OpenSkydive.app to use Whisper"
