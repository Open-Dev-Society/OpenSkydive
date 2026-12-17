#!/bin/bash
# Install the optional model beside OpenSkydive rather than in the app bundle.
set -euo pipefail
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || {
  echo "Caramel-2 requires an Apple silicon Mac." >&2
  exit 1
}
command -v uv >/dev/null || {
  echo "Install uv with 'brew install uv' and run this script again." >&2
  exit 1
}
source_revision=f44268ee688ffb1d857c65905e0e35a5e5dd30f8
model_revision=c9d3330b16626cbbf49339387c67386326aed792
target="$HOME/Library/Application Support/OpenSkydive/Caramel-2"
mkdir -p "$(dirname "$target")"
if [[ ! -e "$target" ]]; then
  git clone https://github.com/naklecha/caramel-2.git "$target"
  git -C "$target" checkout --detach "$source_revision"
fi
cd "$target"
[[ $(git rev-parse HEAD) == "$source_revision" ]] || {
  echo "The Caramel-2 checkout at $target is on a different revision." >&2
  exit 1
}
if [[ ! -x .venv/bin/python ]]; then uv venv --python 3.12 .venv; fi
uv pip install --python .venv/bin/python -r requirements.txt
env -u HF_TOKEN -u HUGGING_FACE_HUB_TOKEN HF_HUB_DISABLE_IMPLICIT_TOKEN=1 HF_HUB_DISABLE_XET=1 \
  .venv/bin/hf download naklecha/caramel-2 --revision "$model_revision" \
    config.json tokenizer.json model.safetensors vocoder.safetensors voices.safetensors --local-dir weights
echo "Caramel-2 is ready. Choose Preferences → Spoken replies → Reply voice in OpenSkydive."
