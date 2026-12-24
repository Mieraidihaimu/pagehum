# Mac release

The Mac app ships as a notarized Apple Silicon download on GitHub Releases, for macOS 15.6+.

## Verification

```sh
./scripts/verify-macos.sh
```

Runs the Mac tests, builds an ad hoc signed Release archive, and checks the bundle with
`scripts/verify-macos-app.py`. It needs Xcode 26.2+ and the Metal toolchain, but no voice models
or signing credentials. GitHub Actions runs it on every pull request. `PAGEHUM_BUILD_DIR` and
`PAGEHUM_VERIFY_OUTPUT` override the output locations.

These builds turn the hardened runtime off. With it on, macOS library validation rejects
frameworks that have no Team ID, and the release app no longer carries the entitlement that
disables that check. Signed releases keep both protections on.

## Build a release

Prerequisites: a `Developer ID Application` certificate in the keychain, and stored notarization
credentials:

```sh
xcrun notarytool store-credentials pagehum-notary
PAGEHUM_NOTARY_PROFILE=pagehum-notary ./scripts/release-macos.sh 1.0
```

The script archives and signs the app, adds license notices, checks the signature and entitlements,
notarizes and staples it, and writes the ZIP and its SHA-256 file to `.build/releases`. Run
`./scripts/release-macos.sh` without arguments to see the optional settings. It does not publish anything.

## Before publishing

1. Download the ZIP through a browser on another Mac, unzip it, and open the app without using
   **Open Anyway**.
2. Read pasted text with a system voice. Download the natural voices and read again; this confirms
   MLX loads under library validation.
3. Relaunch and confirm the library and reading position are still there.
