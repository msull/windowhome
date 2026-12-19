#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CARGO_TARGET_DIR="$PWD/target" MACOSX_DEPLOYMENT_TARGET=13.0
version=$(scripts/version.sh)
name="WindowHome Dev"
bundle_id=local.sully.WindowHome.dev
if [[ ${1:-} == --release ]]; then
    name=WindowHome
    bundle_id=local.sully.WindowHome
    shift
fi
[[ $# -le 1 ]] || exit 2
out=${1:-dist}
mkdir -p "$out"
stage=$(mktemp -d "$out/.build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/$name.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cargo build --release --locked
swiftc -O -target "$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -module-cache-path target/swift-cache \
    -import-objc-header native/Bridge.h native/*.swift target/release/libwindowhome.a -o "$contents/MacOS/$name"
cp native/WindowHome.icns "$contents/Resources/"
cp native/Info.plist "$contents/"
if [[ "$name" != WindowHome ]]; then
    plutil -replace CFBundleIdentifier -string "$bundle_id" "$contents/Info.plist"
    plutil -replace CFBundleExecutable -string "$name" "$contents/Info.plist"
    plutil -replace CFBundleName -string "$name" "$contents/Info.plist"
    plutil -insert CFBundleDisplayName -string "$name" "$contents/Info.plist"
fi
[[ $(plutil -extract CFBundleIdentifier raw "$contents/Info.plist") == "$bundle_id" ]]
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -insert "$key" -string "$version" "$contents/Info.plist"
done
plutil -lint "$contents/Info.plist"
identity=${CODESIGN_IDENTITY:--}
flags=(--force --sign "$identity" --options runtime)
if [[ "$identity" != - ]]; then flags+=(--timestamp); fi
codesign "${flags[@]}" "$app"
codesign --verify --strict --deep "$app"
"$contents/MacOS/$name" --self-test
dest="$out/$name.app"
if [[ -e "$dest" ]]; then
    [[ $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") == "$bundle_id" ]] || exit 1
    mv "$dest" "$stage/previous.app"
fi
if ! mv "$app" "$dest"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dest"; fi
    exit 1
fi
echo "Built $dest ($version)"
