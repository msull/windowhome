#!/bin/bash
# Exercise the publishing sequence without any network or signing credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "$PWD/target/publish-test.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/scripts" "$stage/dist/release" "$stage/bin"
cp scripts/{cask,publish}.sh "$stage/scripts/"
cp dist/local/* "$stage/dist/release/"
scripts/version.sh > "$stage/version"
cd "$stage"
cat > scripts/version.sh <<'SCRIPT'
#!/bin/bash
cat version
SCRIPT
cat > bin/gh <<'SCRIPT'
#!/bin/bash
set -eu
case "$*" in
    "api repos/msull/homebrew-windowhome/commits/main --silent") echo check ;;
    "release create v"*) echo release ;;
    "api repos/msull/homebrew-windowhome/contents/Casks/windowhome.rb --jq .sha")
        [[ -f existing ]] || exit 1
        echo previous ;;
    "api --method PUT repos/msull/homebrew-windowhome/contents/Casks/windowhome.rb "*)
        if [[ -f existing ]]; then [[ "$*" == *"sha=previous"* ]]; fi
        echo update ;;
    *) exit 1 ;;
esac
SCRIPT
cat > bin/curl <<'SCRIPT'
#!/bin/bash
if [[ -f mismatch ]]; then echo wrong; else cat dist/release/*.zip; fi
SCRIPT
chmod +x scripts/version.sh bin/*
export PATH="$stage/bin:$PATH"
export GITHUB_ACTIONS=true GITHUB_REF=refs/heads/main GITHUB_SHA=test GITHUB_REPOSITORY=msull/windowhome
export PUBLISH=true TAP_REPO=msull/homebrew-windowhome GH_TOKEN=mock
expected=$(printf 'check\nrelease\nupdate')
[[ $(scripts/publish.sh) == "$expected" ]]
touch existing
[[ $(scripts/publish.sh) == "$expected" ]]
touch mismatch
if scripts/publish.sh > log 2>&1 || grep -qx update log; then exit 1; fi
if PUBLISH=false scripts/publish.sh > log 2>&1 || grep -qx release log; then exit 1; fi
echo 'Mock release, upgrade and failure checks passed'
