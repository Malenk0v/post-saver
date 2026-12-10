#!/bin/bash
# Builds "Post Saver.app" (with its Safari extension) signed by your own Apple Development
# certificate, so Safari accepts the extension on this Mac. Any free Apple ID works.
#
#   scripts/build-safari.sh [OUTPUT_DIR]      default: .build/safari
#   POST_SAVER_TEAM=ABCDE12345 scripts/build-safari.sh   to pick a team explicitly
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-.build/safari}

if ! xcodebuild -version >/dev/null 2>&1; then
    echo "Xcode is required (the Command Line Tools alone cannot build Safari extensions)." >&2
    echo "Install Xcode from the App Store, open it once, then run this again." >&2
    exit 2
fi

team=${POST_SAVER_TEAM:-}
if [ -z "$team" ]; then
    # The team ID is the OU field of the first Apple Development or Developer ID certificate.
    identity=$(security find-identity -p codesigning -v | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p;s/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
    if [ -n "$identity" ]; then
        team=$(security find-certificate -c "$identity" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/^ *organizationalUnitName *= *//p' | head -1)
    fi
fi
if [ -z "$team" ]; then
    cat >&2 <<'MSG'
No signing certificate found. Safari only loads extensions signed by a developer certificate.
  1. Open Xcode → Settings → Accounts and add your Apple ID (a free one is fine).
  2. Select the team, click "Manage Certificates…", then "+" → "Apple Development".
  3. Run this script again.
MSG
    exit 3
fi
case "$team" in *[!A-Z0-9]*) echo "Unexpected team ID: $team" >&2; exit 2 ;; esac

echo "Building Post Saver for Safari with team $team…"
derived=$(mktemp -d "${TMPDIR:-/tmp}/post-saver-build.XXXXXX")
trap 'rm -rf "$derived"' EXIT
xcodebuild -project PostSaver.xcodeproj -scheme PostSaver -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived" DEVELOPMENT_TEAM="$team" build -quiet
mkdir -p "$out"
rm -rf "$out/Post Saver.app"
ditto "$derived/Build/Products/Release/Post Saver.app" "$out/Post Saver.app"
echo "$out/Post Saver.app"
