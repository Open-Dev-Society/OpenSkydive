# Distributing OpenSkydive for Apple silicon

The disk image script packages the committed source at HEAD in a temporary directory. Changes in your working tree stay out of the build. It leaves the local installation and its permissions alone. Start from an Apple silicon Mac with the [source build prerequisites](../README.md#build-from-source) and CMake. Check the version in Info.plist before tagging.

## Early previews

Run `bash Scripts/package-dmg.sh --preview`. This creates an ad-hoc signed app with an Applications shortcut in a compressed disk image. The app has no Apple notarization and Gatekeeper may block it. Only distribute this as a clearly marked preview, with that warning wherever you offer it. Never ask users to disable Gatekeeper.

## Developer ID distribution

Install a Developer ID Application signing identity with its private key and store notarization credentials in a named Keychain profile using `xcrun notarytool store-credentials`. Keep keys and credentials outside the repository. Review [Apple’s notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

```sh
DEVELOPER_ID='Developer ID Application: YOUR ORGANIZATION (TEAMID)' \
NOTARY_PROFILE='OpenSkydive' bash Scripts/package-dmg.sh --notarize
```

This option sends the signed image to Apple. It signs the nested executables and main app with the hardened runtime, grants the main app the audio input entitlement, signs the image, requests notarization and validates the stapled ticket. Check a quarantined download on a separate clean Mac before marketing it as ready for general distribution.

## Publish a version

1. Check the reported commit, image and matching SHA-256 file in `build/releases/`. Mount the image, verify its app signature and check the Applications link. Confirm the app launches on a clean test Mac with the expected permission prompts. Test both speech engines and a follow-up voice command.
2. Create a GitHub release targeting that exact source commit. Include the DMG and checksum. Preserve previous release URLs. Include hardware, minimum system, signing status, optional dependencies and a source link.
3. Compare a fresh public download with the original. Update the repository README, home page, installation guide, software metadata and sitemap before deploying the website.
4. The disk image carries the Whisper worker. Weights stay separate. The [local model guide](https://openskydive.opendevsociety.org/local-whisper/) includes the checksum and setup instructions.
