#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
stage=$(mktemp -d .build/chrome-stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/icons"
cp -R Chrome/. "$stage/"
cp Extension/capture.js "$stage/"
for size in 16 32 128; do cp "App/Assets.xcassets/AppIcon.appiconset/icon-$size.png" "$stage/icons/$size.png"; done
cp Chrome/icon-48.png "$stage/icons/48.png"
rm "$stage/icon-48.png"
(cd "$stage" && zip -q -r ../post-saver-chrome.new.zip . -x '*.DS_Store')
mv .build/post-saver-chrome.new.zip .build/post-saver-chrome.zip
echo ".build/post-saver-chrome.zip"
