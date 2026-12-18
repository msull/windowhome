#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HOMEBREW_DEVELOPER=1 HOMEBREW_NO_AUTO_UPDATE=1
cd "${1:-dist/local}"
brew ruby -e '
  require "cask/cask_loader"
  require "digest"
  dir = Dir.pwd
  cask = Cask::CaskLoader::FromContentLoader.new(File.read("#{dir}/windowhome.rb")).load(config: nil)
  name = "WindowHome-#{cask.version}-arm64.zip"
  abort "Invalid URL" unless cask.url.to_s.end_with?("/releases/download/v#{cask.version}/#{name}")
  abort "Wrong checksum" unless cask.sha256.to_s == Digest::SHA256.file("#{dir}/#{name}").hexdigest
  abort "Missing app" unless cask.artifacts.any? { |a| a.is_a?(Cask::Artifact::App) && File.basename(a.source) == "WindowHome.app" }
  puts "Homebrew verified #{cask.url}"
'
