#!/bin/bash
# Build a local, all-in-one Apple silicon preview from verified model files.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
usage="Usage: $0 /path/to/caramel-2 /path/to/demo.wav [/path/to/output.dmg]"
source_dir=$(cd "${1:?$usage}" && pwd)
demo=$(realpath "${2:?$usage}")
output=${3:-build/releases/OpenSkydive-Offline-Preview-arm64.dmg}
[[ $output == /* ]] || output="$PWD/$output"

caramel_revision=f44268ee688ffb1d857c65905e0e35a5e5dd30f8
[[ $(git -C "$source_dir" rev-parse HEAD) == "$caramel_revision" ]]
[[ -s "$demo" ]]
whisper="$HOME/Library/Application Support/OpenSkydive/Models/ggml-large-v3-turbo-q5_0.bin"
printf '%s  %s\n' 394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2 "$whisper" | shasum -a 256 -c -
(
  cd "$source_dir/weights"
  shasum -a 256 -c <<'HASHES'
8e1d5c0363d9cc824d7ac4030c7e67234c4a518566d9ad15b9275b634d2b937e  config.json
f8984687e4a92a3503d521396d454b7d68e9fdaab2a0288eb3536c7c1aa4bc20  tokenizer.json
8b450164f911c252e4bf3c6814acc4baf7c1c77d9c991fa0c129da07a87ff08a  model.safetensors
ca9f684d651c06ce388a091300afac81675102c10a11b39f4454adc721fe1e73  vocoder.safetensors
d7d9b56e15e1a2be6a4200cfae415a86f3c91ef6122a85a1a35ff747dd6f76f1  voices.safetensors
HASHES
)

if [[ ! -x build/speech/static/WhisperWorker ]]; then bash Speech/build.sh; fi
env -u OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY -u OPEN_SKYDIVE_SPARKLE_APPCAST SIGN_IDENTITY=- bash build.sh --release
work=$(mktemp -d /private/tmp/openskydive-offline.XXXXXXXX)
mountpoint="$work/check"
cleanup() {
  if mount | grep -F " on $mountpoint (" >/dev/null; then
    hdiutil detach "$mountpoint" -quiet || return
  fi
  rm -r "$work"
}
trap cleanup EXIT
mkdir -p "$work/volume" "$(dirname "$output")"
app="$work/OpenSkydive.app"
ditto --noextattr --noqtn build/release-build/OpenSkydive.app "$app"
resources="$app/Contents/Resources"
caramel="$resources/Caramel-2"
mkdir -p "$caramel/weights" "$resources/Models"
cp "$source_dir/weights/"{config.json,tokenizer.json,model.safetensors,vocoder.safetensors,voices.safetensors} "$caramel/weights/"
for file in caramel.py web.py LICENSE NOTICE; do
  git -C "$source_dir" show "$caramel_revision:$file" >"$caramel/$file"
done
cp "$whisper" "$resources/Models/"
cp LICENSE THIRD_PARTY.md "$resources/"
printf '%s\n' "https://github.com/Open-Dev-Society/OpenSkydive/tree/$(git rev-parse HEAD)" >"$resources/SOURCE.txt"

# Use the relocatable uv-managed CPython distribution, rather than a venv
# whose shebangs and configuration point back to this Mac.
uv python install 3.12.14
python=$(uv python find --managed-python 3.12.14)
runtime=$(dirname "$(dirname "$(realpath "$python")")")
ditto --noextattr --noqtn "$runtime" "$caramel/Python"
uv pip install --python "$python" --target "$caramel/Python/lib/python3.12/site-packages" --no-deps \
  mlx==0.32.5 mlx-metal==0.32.5 tokenizers==0.22.2 numpy==2.2.6 scipy==1.15.3 \
  soundfile==0.13.1 pyloudnorm==0.2.0 cffi==2.1.1 pycparser==3.12
python="$caramel/Python/bin/python3.12"
"$python" -I -B -c 'import sys, mlx.core, numpy, pyloudnorm, scipy, soundfile, tokenizers; assert "Caramel-2/Python" in sys.prefix; assert mlx.core.metal.is_available()'

# Sign nested Mach-O code before sealing the model and the rest of the app.
while IFS= read -r -d '' binary; do
  if ! codesign --verify --strict "$binary" 2>/dev/null; then
    codesign --force --sign - "$binary"
  fi
done < <(find "$caramel/Python" -type f \( -name '*.so' -o -name '*.dylib' -o -path "$caramel/Python/bin/python3.12" \) -print0)
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

volume="$work/volume"
package="$work/Install OpenSkydive.pkg"
bash Scripts/package-pkg.sh "$app" "$package"
# Create the Finder layout on a small image, then resize it and write the
# installer with a byte copy. dmgbuild's ditto path drops large flat packages.
printf '\n' > "$volume/Install OpenSkydive.pkg"
cp "$demo" "$volume/Listen to the Demo.wav"
cp "$resources/AppIcon.icns" "$volume/Volume.icns"
sips -s format png -Z 550 site/public/compare/cursor-parachute.svg --out "$work/Parachute.png" >/dev/null
xcrun swift Installer/OfflineArtwork.swift "$work/Parachute.png" "$volume/Finder Background.png"

uvx --python 3.12 --from dmgbuild==1.6.7 dmgbuild -s Installer/OfflineLayout.py -D "payload=$volume" \
  "OpenSkydive Offline" "$work/layout.dmg"
mkdir "$mountpoint"
package_bytes=$(stat -f %z "$package")
image_mib=$(( (package_bytes + 1048575) / 1048576 + 192 ))
hdiutil resize -size "${image_mib}m" "$work/layout.dmg"
hdiutil attach -nobrowse -mountpoint "$mountpoint" "$work/layout.dmg" -quiet
available_kib=$(df -k "$mountpoint" | awk 'END {print $4}')
[[ $((available_kib * 1024)) -gt "$package_bytes" ]]
cat "$package" > "$mountpoint/Install OpenSkydive.pkg"
cmp "$package" "$mountpoint/Install OpenSkydive.pkg"
hdiutil detach "$mountpoint" -quiet
# The installer payload is already compressed.
hdiutil convert "$work/layout.dmg" -format UDRO -o "$work/OpenSkydive.dmg"
hdiutil verify "$work/OpenSkydive.dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$mountpoint" "$work/OpenSkydive.dmg" -quiet
cmp "$package" "$mountpoint/Install OpenSkydive.pkg"
cmp "$demo" "$mountpoint/Listen to the Demo.wav"
[[ -s "$mountpoint/.DS_Store" ]]
hdiutil detach "$mountpoint" -quiet
mv "$work/OpenSkydive.dmg" "$output"
(
  cd "$(dirname "$output")"
  shasum -a 256 "$(basename "$output")" | tee "$(basename "$output").sha256"
)
