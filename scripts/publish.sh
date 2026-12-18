#!/bin/bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REF:-} == refs/heads/main && ${PUBLISH:-} == true ]] || exit 1
: "${GH_TOKEN:?}" "${TAP_REPO:?}" "${GITHUB_SHA:?}"
version=$(scripts/version.sh)
tag="v$version"
zip="WindowHome-$version-arm64.zip"
dir=dist/release
(cd "$dir" && shasum -a 256 -c --quiet "$zip.sha256")
scripts/cask.sh "$TAP_REPO" "$version" "$(cut -d' ' -f1 "$dir/$zip.sha256")" | cmp - "$dir/windowhome.rb"
# A split tap tags its own main commit. A combined repo tags the exact source build.
target=main
if [[ "$TAP_REPO" == "$GITHUB_REPOSITORY" ]]; then target=$GITHUB_SHA; fi
gh api "repos/$TAP_REPO/commits/main" --silent
gh release create "$tag" "$dir/$zip" "$dir/$zip.sha256" --repo "$TAP_REPO" --target "$target" \
    --title "WindowHome $version" --notes "Apple Silicon, macOS 13 or later. Built from $GITHUB_SHA. Install with brew install --cask ${TAP_REPO%/*}/windowhome/windowhome."
# Publish the cask only after the release file is available and byte-identical.
url="https://github.com/$TAP_REPO/releases/download/$tag/$zip"
curl --fail --location --silent --show-error --retry 4 --retry-all-errors "$url" | cmp - "$dir/$zip"
endpoint="repos/$TAP_REPO/contents/Casks/windowhome.rb"
args=()
if previous=$(gh api "$endpoint" --jq .sha 2>/dev/null); then args+=(-f "sha=$previous"); fi
gh api --method PUT "$endpoint" -f "message=WindowHome $version" -f branch=main \
    -f "content=$(base64 < "$dir/windowhome.rb" | tr -d '\n')" ${args[@]+"${args[@]}"} --silent
