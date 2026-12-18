#!/bin/bash
set -euo pipefail
repo=$1 version=$2 sum=$3
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/homebrew-windowhome$ ]] || exit 1
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
[[ "$sum" =~ ^[a-f0-9]{64}$ ]] || exit 1
cat <<RUBY
cask "windowhome" do
  version "$version"
  sha256 "$sum"

  url "https://github.com/$repo/releases/download/v#{version}/WindowHome-#{version}-arm64.zip"
  name "WindowHome"
  desc "Move windows to app homes and work zones for each display setup"
  homepage "https://github.com/$repo"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "WindowHome.app"

  uninstall quit: "local.sully.WindowHome"

  zap trash: "~/Library/Application Support/WindowHome"
end
RUBY
