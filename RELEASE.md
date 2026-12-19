# Distributing WindowHome

The initial build targets Apple Silicon and macOS 13 or newer. The bundle keeps the original identifier and layout path. Changing from an ad hoc build to Developer ID may require a one-time Accessibility grant. Use Homebrew for updates. Quit WindowHome before upgrading.

## Local rehearsal

Run `scripts/check.sh` from the project root with Homebrew, Swift and Rust installed. This runs Rust checks, builds the app with hardened runtime, makes a ZIP in `dist/local`, unpacks and verifies the app, runs its bridge self-test, loads the generated cask in Homebrew, and exercises the release sequence against fake GitHub and download commands. The local archive is ad hoc signed and intended for this Mac. Never publish it. Homebrew's Ruby loader is an internal API and may need adaptation after a Homebrew update.

For interactive testing, run `scripts/build.sh` to build `dist/WindowHome Dev.app`. Packaging explicitly uses `scripts/build.sh --release` for both rehearsal and distribution to preserve the published name and identifier.

To build with an installed signing identity, set `CODESIGN_IDENTITY` to its SHA-1 fingerprint and run `scripts/build.sh`. To rebuild the icon after editing the drawing, run

```sh
mkdir -p target/WindowHome.iconset
swift scripts/icon.swift target/WindowHome.iconset
iconutil -c icns target/WindowHome.iconset -o native/WindowHome.icns
```

## One-time setup

1. Push the source to a GitHub repository with a main branch. Create the public tap `msull/homebrew-windowhome` with an initial README on main. A combined public source/tap repository also works. For another owner set the Actions variable `TAP_REPO` to `owner/homebrew-windowhome`.
2. Configure the GitHub Actions environment `release` with main-only deployment and a required reviewer where available. The workflow also checks the ref. Protect workflow edits and review the source before dispatch.
3. Set the environment secrets below using GitHub settings or secure standard input. Keep signing material outside this checkout. The signing secret names match Switchboard. Each repository needs access separately.

| Secret | Value |
| --- | --- |
| MACOS_CERTIFICATE_P12 | Base64 of a Developer ID Application certificate and private key exported as PKCS#12 |
| MACOS_CERTIFICATE_PASSWORD | Export password |
| NOTARY_KEY_P8 | Raw App Store Connect team API private key, including PEM lines |
| NOTARY_KEY_ID | Key ID |
| NOTARY_ISSUER_ID | Issuer UUID |
| TAP_TOKEN | Fine-grained GitHub token scoped to the tap with Contents read/write, only needed for publishing |

The tap must allow this token to commit `Casks/windowhome.rb` to main. No source repository write permission is needed for a split tap. The public release notes contain the source commit SHA. The split tap's version tag identifies its pre-update commit.

## Release

1. Set the numeric version in Cargo.toml, refresh Cargo.lock with `cargo check`, and land both on main. Use 0.1.0 for the first release. Wait for CI.
2. Run **Release** on main with **publish** unchecked. This submits the signed bundle to Apple. The workflow requires Accepted status, staples the ticket, rebuilds the ZIP, checks the extracted app with Gatekeeper and uploads the ZIP, SHA-256 file and cask as a workflow artifact. It creates no public release. Test the artifact on another Mac.
3. When approved, run **Release** again on the same commit with **publish** checked. It builds and notarizes again. The cask uses the final ZIP's checksum. After publishing, it downloads the public ZIP and compares its bytes before writing the cask.
4. On a clean Mac run `brew install --cask msull/windowhome/windowhome`, then `open -a WindowHome`. Grant Accessibility and test Keep, Zone 1 and Home. For upgrades use `brew update` and `brew upgrade --cask windowhome`. Normal uninstall preserves layouts. Adding `--zap` removes them.

If a release exists but the cask update failed, retrieve the workflow artifact from that publishing run. Verify the public download against the artifact's checksum before committing its exact windowhome.rb to Casks/windowhome.rb in the tap. Never replace a published ZIP under an existing version. For a bad build, revert the cask commit and ship a higher patch version.

See [Homebrew taps](https://docs.brew.sh/Taps) and [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
