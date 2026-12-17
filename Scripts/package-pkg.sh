#!/bin/bash
# Build a branded Installer package from an already signed OpenSkydive app.
set -euo pipefail
cd "$(dirname "$0")/.."

app=${1:-build/OpenSkydive.app}
default_out=build/releases
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
variant=preview
if [[ -n ${DEVELOPER_ID_INSTALLER:-} ]]; then
  : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name for a signed product}"
  variant=notarized
fi
output=${2:-"$default_out/OpenSkydive-$version-$variant-arm64.pkg"}
[[ $output == /* ]] || output="$PWD/$output"

[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist") == org.opendevsociety.openskydive ]]
codesign --verify --deep --strict "$app"
lipo -verify_arch arm64 "$app/Contents/MacOS/OpenSkydive"
if [[ $variant == notarized ]]; then
  codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
fi

work=$(mktemp -d /private/tmp/openskydive-pkg.XXXXXXXX)
trap 'rm -r "$work"' EXIT
mkdir -p "$work/root" "$work/resources" "$(dirname "$output")"
ditto --noextattr --noqtn "$app" "$work/root/OpenSkydive.app"
pkgbuild --analyze --root "$work/root" "$work/component.plist"
python3 - "$work/component.plist" <<'COMPONENT'
from pathlib import Path
import plistlib
import sys

path = Path(sys.argv[1])
components = plistlib.loads(path.read_bytes())
assert len(components) == 1 and components[0]["RootRelativeBundlePath"] == "OpenSkydive.app"
components[0].update(
    BundleIsRelocatable=False,
    BundleIsVersionChecked=True,
    BundleHasStrictIdentifier=True,
    BundleOverwriteAction="upgrade",
)
path.write_bytes(plistlib.dumps(components))
COMPONENT
pkgbuild --root "$work/root" --component-plist "$work/component.plist" \
  --identifier org.opendevsociety.openskydive.installer --version "$version" \
  --install-location /Applications "$work/OpenSkydiveComponent.pkg"

cp Installer/Conclusion.rtf "$work/resources/"
edition=standard
if [[ -f "$app/Contents/Resources/Caramel-2/weights/model.safetensors" ]]; then
  edition=offline
  python3 - "$work/resources/Conclusion.rtf" <<'CONCLUSION'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text().rstrip()
studio = r"Open Preferences > Spoken replies > Reply voice to choose a Caramel voice or open Voice Studio.\par"
path.write_text(text[:-1] + studio + "\n}\n")
CONCLUSION
fi
sips -s format png -Z 235 site/public/compare/cursor-parachute.svg --out "$work/illustration.png" >/dev/null
python3 - "$work" "$variant" "$edition" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
note = (
    "This early preview has no Apple notarization. Install it only if you trust this build."
    if sys.argv[2] == "preview"
    else "OpenSkydive needs your approval to listen or control other apps."
)
art = (root / "illustration.png").read_bytes().hex()
header = r"{\rtf1\ansi\deff0{\fonttbl{\f0 Helvetica;}}{\colortbl;\red18\green99\blue235;}"
title = r"\pard\sa180\f0\fs46\b\cf1 OpenSkydive\cf0\b0\par "
description = r"\fs26 A voice assistant for your Mac.\par "
picture = r"{\pict\pngblip\picwgoal2700\pichgoal2194 " + art + r"}\par "
details = (
    r"\sa150 OpenSkydive installs in Applications and runs in the menu bar."
    r" Quit any running copy before continuing. Apple silicon and macOS 26 or later are required.\par "
)
if sys.argv[3] == "offline":
    details += r"Whisper transcription, Caramel-2 voices and Voice Studio are included and can run offline.\par "
(root / "resources" / "Welcome.rtf").write_text(header + title + description + picture + details + note + "}")
PY

sign_args=()
if [[ $variant == notarized ]]; then
  sign_args=(--sign "$DEVELOPER_ID_INSTALLER")
fi
productbuild ${sign_args[@]+"${sign_args[@]}"} --distribution Installer/Distribution.xml \
  --resources "$work/resources" --package-path "$work" "$work/OpenSkydive.pkg"
if [[ $variant == notarized ]]; then
  xcrun notarytool submit "$work/OpenSkydive.pkg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$work/OpenSkydive.pkg"
  xcrun stapler validate "$work/OpenSkydive.pkg"
  spctl --assess --type install "$work/OpenSkydive.pkg"
fi
mv "$work/OpenSkydive.pkg" "$output"
(
  cd "$(dirname "$output")"
  shasum -a 256 "$(basename "$output")" | tee "$(basename "$output").sha256"
)
