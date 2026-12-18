#!/bin/bash
# Run only on a disposable macOS runner. Keep the keychain scoped to this job.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REF:-} == refs/heads/main ]] || exit 1
: "${MACOS_CERTIFICATE_P12:?}" "${MACOS_CERTIFICATE_PASSWORD:?}" "${NOTARY_KEY_P8:?}"
umask 077
tmp=$(mktemp -d "$RUNNER_TEMP/windowhome.XXXXXX")
keychain="$tmp/release.keychain-db"
cleanup() {
    security delete-keychain "$keychain" 2>/dev/null || true
    rm -rf "$tmp"
}
trap cleanup EXIT
pw=$(openssl rand -hex 24)
printf '%s' "$MACOS_CERTIFICATE_P12" | base64 -D > "$tmp/sign.p12"
export NOTARY_KEY_PATH="$tmp/notary.p8"
printf '%s\n' "$NOTARY_KEY_P8" > "$NOTARY_KEY_PATH"
unset MACOS_CERTIFICATE_P12 NOTARY_KEY_P8
security create-keychain -p "$pw" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$pw" "$keychain"
security import "$tmp/sign.p12" -k "$keychain" -P "$MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
unset MACOS_CERTIFICATE_PASSWORD
rm "$tmp/sign.p12"
security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" login.keychain-db
CODESIGN_IDENTITY=$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/ {print $2}')
[[ "$CODESIGN_IDENTITY" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo "Expected one Developer ID Application identity" >&2; exit 1; }
export CODESIGN_IDENTITY
umask 022
scripts/package.sh --notarize
