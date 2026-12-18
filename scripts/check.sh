#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CARGO_TARGET_DIR="$PWD/target"
cargo fmt --all --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
for script in scripts/*.sh; do bash -n "$script"; done
scripts/package.sh --local
scripts/check-cask.sh
if [[ -z ${TAP_REPO:-} || "$TAP_REPO" == msull/homebrew-windowhome ]]; then scripts/test-publish.sh; fi
