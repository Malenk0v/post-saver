#!/bin/bash
# Maintainers: builds a Developer ID–signed, notarized Post Saver.app for the Homebrew cask
# and GitHub releases. Others can run it without a Developer ID; use build-safari.sh instead.
#
# Needs (Apple Developer Program):
#   POST_SAVER_TEAM      your team ID
#   NOTARY_PROFILE       a notarytool keychain profile:
#                        xcrun notarytool store-credentials NOTARY_PROFILE --apple-id … --team-id …
# Produces .build/post-saver-safari.tar.gz
set -euo pipefail
cd "$(dirname "$0")/.."
: "${POST_SAVER_TEAM:?Set POST_SAVER_TEAM to your Apple team ID}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
security find-identity -p codesigning -v | grep -q "Developer ID Application" ||
    { echo "No 'Developer ID Application' certificate in the keychain." >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/post-saver-release.XXXXXX")
trap 'rm -rf "$work"' EXIT
xcodebuild -project PostSaver.xcodeproj -scheme PostSaver -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$work/derived" DEVELOPMENT_TEAM="$POST_SAVER_TEAM" \
    CODE_SIGN_IDENTITY="Developer ID Application" OTHER_CODE_SIGN_FLAGS="--timestamp" build -quiet
app="$work/derived/Build/Products/Release/Post Saver.app"
codesign --verify --deep --strict "$app"

ditto -c -k --keepParent "$app" "$work/notarize.zip"
xcrun notarytool submit "$work/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
spctl --assess --type execute "$app"

mkdir -p .build
COPYFILE_DISABLE=1 tar -czf .build/post-saver-safari.tar.gz -C "$(dirname "$app")" "Post Saver.app"
echo ".build/post-saver-safari.tar.gz"
