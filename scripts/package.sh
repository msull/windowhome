#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:---local}
[[ $# -le 1 && ( "$mode" == --local || "$mode" == --notarize ) ]] || exit 2
[[ $(uname -m) == arm64 ]] || { echo "Packages require Apple Silicon" >&2; exit 1; }
if [[ "$mode" == --notarize ]]; then
    : "${CODESIGN_IDENTITY:?}" "${NOTARY_KEY_PATH:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"
    [[ "$CODESIGN_IDENTITY" != - && -s "$NOTARY_KEY_PATH" ]]
    out=dist/release
else
    out=dist/local
fi
version=$(scripts/version.sh)
repo=${TAP_REPO:-msull/homebrew-windowhome}
mkdir -p "$out"
work=$(mktemp -d "$out/.package.XXXXXX")
trap 'rm -rf "$work"' EXIT
scripts/build.sh --release "$work"
app="$work/WindowHome.app"
name="WindowHome-$version-arm64.zip"
if [[ "$mode" == --notarize ]]; then
    codesign -dvv "$app" 2>&1 | grep '^Authority=Developer ID Application:'
    ditto -c -k --keepParent "$app" "$work/submit.zip"
    xcrun notarytool submit "$work/submit.zip" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" \
        --issuer "$NOTARY_ISSUER_ID" --wait --output-format json > "$work/submission.json"
    cat "$work/submission.json"
    [[ $(plutil -extract status raw "$work/submission.json") == Accepted ]]
    xcrun stapler staple "$app"
fi
ditto -c -k --keepParent "$app" "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
ditto -x -k "$work/$name" "$work/check"
check="$work/check/WindowHome.app"
codesign --verify --strict --deep "$check"
if [[ "$mode" == --notarize ]]; then
    xcrun stapler validate "$check"
    spctl --assess --type execute --verbose "$check"
fi
"$check/Contents/MacOS/WindowHome" --self-test
scripts/cask.sh "$repo" "$version" "$(cut -d' ' -f1 "$work/$name.sha256")" > "$work/windowhome.rb"
ruby -c "$work/windowhome.rb"
mv "$work/$name" "$work/$name.sha256" "$work/windowhome.rb" "$out/"
echo "Verified $out/$name"
