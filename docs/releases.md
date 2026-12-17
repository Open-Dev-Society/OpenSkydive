# Build and publish OpenSkydive for Mac

The app menu puts listening, typing and the notch at the top. Open **Updates** to check manually, change scheduled checks or view release notes.

## Preview installer

Run `bash build.sh --release` to build a separate app in `build/release-build`. To package it, run:

```sh
bash Scripts/package-pkg.sh build/release-build/OpenSkydive.app
```

The package includes a welcome screen and installs a single app in Applications on Apple silicon with macOS 26 or later. Quit any running copy first. The preview package is unsigned and the app is ad-hoc signed. The packaging scripts generate a SHA-256 file alongside each package or disk image.

Preview builds check the Open Dev Society GitHub releases once a day by default. An available update changes the menu bar icon and adds a release link to **Updates**. Installation is manual. Replacing an ad-hoc signed copy can require granting Device Control again. Turn off **Check automatically** in the Updates menu to disable scheduled checks.

## Compact preview DMG

The compact preview includes the branded installer, the optional voice setup guide, the Whisper engine and an optional Caramel setup script. Users can start with macOS speech. They can download the verified Whisper Turbo weights from **Preferences → Transcription** or add the Caramel runtime and voices by following the guide.

```sh
bash Scripts/package-compact-dmg.sh
```

## All-in-one offline DMG

The offline image includes the same branded installer, the listening demo, and one app with the Whisper model, both Caramel-2 voices and a relocatable Python runtime. Open **Install OpenSkydive** in the image, then launch OpenSkydive from Applications. Find **Voice Studio** under **Preferences → Spoken replies → Reply voice**. It runs in your browser on loopback and writes WAV files to `~/Library/Application Support/OpenSkydive/Voice Studio`.

To build the offline preview on Apple silicon, install `uv`, obtain the models using `Scripts/install-whisper.sh` and `Scripts/setup-caramel.sh`, and pass the Caramel source checkout and a WAV demo to the packager. The script verifies the model files against pinned SHA-256 hashes. It produces an unnotarized DMG and its SHA-256 file.

```sh
bash Scripts/package-offline-dmg.sh /path/to/caramel-2 /path/to/demo.wav
```

The offline package includes the speech models. Any hosted AI provider you choose still uses its own sign-in and network connection.

## Signed releases and automatic installation

Use a **Developer ID Application** certificate for the app. A signed package also needs a **Developer ID Installer** certificate and a notarytool Keychain profile. Keep the application identifier and signing team consistent across releases. [Apple’s packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

1. Increment `CFBundleVersion` in Info.plist for every distributed build. Update `CFBundleShortVersionString` and `OpenSkydiveReleaseTag` to match the release.
2. Run `bash Scripts/fetch-sparkle.sh` to fetch the pinned Sparkle release. Generate a dedicated key with `build/sparkle/bin/generate_keys --account OpenSkydive`. Export just the public key as `OPEN_SKYDIVE_SPARKLE_PUBLIC_KEY`. Keep the private key in the signing Keychain.
3. Set `OPEN_SKYDIVE_SPARKLE_APPCAST` to the HTTPS URL where `appcast.xml` will be published. Build with `bash Scripts/package-dmg.sh --notarize`, using `DEVELOPER_ID` and `NOTARY_PROFILE`. The app will embed Sparkle, verify the signed feed and verify the archive before extraction. Keep those fields and the public key consistent across releases.
4. Use that notarized DMG as the Sparkle update archive. Put current and previous archives in a release directory, set `SPARKLE_DOWNLOAD_PREFIX` to the HTTPS base URL for their filenames, and run `bash Scripts/make-appcast.sh /path/to/archives`. Upload the archives first. Publish the generated, signed appcast and any linked release notes at the configured URLs. Re-run the generator if you edit the feed.
5. To offer a notarized package, use `Scripts/package-pkg.sh` with the Developer ID-signed app and set `DEVELOPER_ID_INSTALLER` and `NOTARY_PROFILE`. The .pkg is for fresh installations. The Sparkle feed uses an app-bearing DMG or ZIP.
6. Verify a clean installation and an update from the last distributed build on a Mac. Check that the update leaves saved routines intact and that Device Control still works. Automatic installation is opt-in under **Updates → Install automatically**.

[Setting up Sparkle](https://sparkle-project.org/documentation/) · [Producing a signed appcast](https://sparkle-project.org/documentation/publishing/)
