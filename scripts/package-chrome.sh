#!/bin/bash
# Builds .build/post-saver-chrome.zip (and .tar.gz for Homebrew) with a single "Post Saver for Chrome" folder inside.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
stage=$(mktemp -d .build/chrome-stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
root="$stage/Post Saver for Chrome"
mkdir -p "$root/icons"
cp -R Chrome/. "$root/"
cp Extension/capture.js "$root/"
for size in 16 32 128 256; do cp "App/Assets.xcassets/AppIcon.appiconset/icon-$size.png" "$root/icons/$size.png"; done
cp Chrome/icon-48.png "$root/icons/48.png"
rm "$root/icon-48.png"
rm -f .build/post-saver-chrome.new.zip
(cd "$stage" && zip -q -r ../post-saver-chrome.new.zip "Post Saver for Chrome" -x '*.DS_Store')
mv .build/post-saver-chrome.new.zip .build/post-saver-chrome.zip
# Homebrew prefers tarballs; same contents.
COPYFILE_DISABLE=1 tar -czf .build/post-saver-chrome.tar.gz -C "$stage" --exclude .DS_Store "Post Saver for Chrome"
echo ".build/post-saver-chrome.zip"
echo ".build/post-saver-chrome.tar.gz"
