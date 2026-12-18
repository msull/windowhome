#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CARGO_TARGET_DIR="$PWD/target"
app=dist/WindowHome.app
mkdir -p "$app/Contents/MacOS"
cargo build --release --locked
swiftc -O -module-cache-path target/swift-cache -import-objc-header native/Bridge.h native/*.swift target/release/libwindowhome.a -o "$app/Contents/MacOS/WindowHome"
cp native/Info.plist "$app/Contents/"
codesign --force --sign - "$app"
"$app/Contents/MacOS/WindowHome" --self-test
