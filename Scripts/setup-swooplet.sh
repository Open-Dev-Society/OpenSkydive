#!/bin/bash
# Install optional offline computer-use weights on an Apple silicon Mac.
set -euo pipefail
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || {
  echo "Swooplet setup requires an Apple silicon Mac." >&2
  exit 1
}
target="$HOME/Library/Application Support/OpenSkydive/Swooplet"
mkdir -p "$target"
cd "$target"
download() {
  local url=$1 destination=$2 checksum=$3
  if [[ -f "$destination" ]] &&
    printf '%s  %s\n' "$checksum" "$destination" | shasum -a 256 -c -s; then
    return
  fi
  echo "Downloading $destination…"
  curl --fail --location --retry 3 --connect-timeout 15 --continue-at - --output "$destination.part" "$url"
  printf '%s  %s\n' "$checksum" "$destination.part" | shasum -a 256 -c -
  mv "$destination.part" "$destination"
}
runtime="llama-b13368-bin-macos-arm64.tar.gz"
if [[ ! -x runtime/llama-server ]]; then
  download "https://github.com/ggml-org/llama.cpp/releases/download/b13368/$runtime" "$runtime" \
    615d610946ca893197d29d6fe4fced29db4a65aafc06c6883617902cdf8b066c
  mkdir -p runtime
  tar -xzf "$runtime" -C runtime --strip-components=1
fi
base="https://huggingface.co/kareemgameel/Swooplet-Omni-2B/resolve/0f8d064e60c59f5667f71f74227ac145b0d3e4b9"
model="Swooplet-Omni-2B.Q4_K_M.gguf"
download "$base/$model?download=true" "$model" 87e863020ea6678a1ad8ff6458591e38930f008ce353d1fdbed2e1b8b9c2e05b
if [[ "${1:-}" == "--with-vision" ]]; then
  projector="Swooplet-Omni-2B.mmproj-Q4_K_M.gguf"
  download "$base/$projector?download=true" "$projector" 2fcbe4b22db0732dbf5dd7216a1c952835a5d5f13aab9ee3b4bcddc83310c6df
fi
echo "Ready. Select Swooplet · Local in the OpenSkydive menu."
