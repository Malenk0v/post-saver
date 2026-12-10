#!/bin/bash
# Post Saver installer for macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash -s -- chrome
#   curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash -s -- safari
#
# With no argument it installs for every supported browser it finds.
# Nothing here needs sudo. Re-running it updates an existing install.
set -euo pipefail

REPO="Malenk0v/post-saver"
SUPPORT="$HOME/Library/Application Support/Post Saver"
CHROME_DIR="$SUPPORT/Chrome"
target=${1:-auto}

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
step() { printf '\033[34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || fail "This installer is for macOS. On other systems follow the manual steps in INSTALL.md."
case "$target" in auto|chrome|safari|all) ;; *) fail "Unknown option '$target'. Use chrome, safari or all." ;; esac

work=$(mktemp -d "${TMPDIR:-/tmp}/post-saver-install.XXXXXX")
trap 'rm -rf "$work"' EXIT

latest_json() {
    [ -f "$work/release.json" ] || curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" -o "$work/release.json"
    cat "$work/release.json"
}

# Reads one field from the release JSON with tools every Mac has.
json_field() { plutil -extract "$1" raw -o - - 2>/dev/null; }

asset_digest() {
    local name=$1 index=0 current
    while current=$(latest_json | json_field "assets.$index.name"); do
        if [ "$current" = "$name" ]; then
            latest_json | json_field "assets.$index.digest" | sed 's/^sha256://'
            return
        fi
        index=$((index + 1))
    done
}

has_xcode() { xcodebuild -version >/dev/null 2>&1; }

has_chrome() { [ -d "/Applications/Google Chrome.app" ] || [ -d "$HOME/Applications/Google Chrome.app" ]; }

install_chrome() {
    bold "Post Saver for Chrome"
    step "Downloading the latest release…"
    curl -fsSL "https://github.com/$REPO/releases/latest/download/post-saver-chrome.zip" -o "$work/chrome.zip"
    expected=$(asset_digest post-saver-chrome.zip || true)
    if [ -n "${expected:-}" ]; then
        actual=$(shasum -a 256 "$work/chrome.zip" | cut -d' ' -f1)
        [ "$actual" = "$expected" ] || fail "Checksum mismatch for post-saver-chrome.zip. Nothing was installed."
        step "Checksum verified."
    fi
    ditto -x -k "$work/chrome.zip" "$work/chrome"
    # Older releases had the files at the top level of the ZIP.
    source_dir="$work/chrome/Post Saver for Chrome"
    [ -f "$source_dir/manifest.json" ] || source_dir="$work/chrome"
    [ -f "$source_dir/manifest.json" ] || fail "The download did not contain a Chrome extension."
    mkdir -p "$SUPPORT"
    rm -rf "$CHROME_DIR.new"
    ditto "$source_dir" "$CHROME_DIR.new"
    rm -rf "$CHROME_DIR"
    mv "$CHROME_DIR.new" "$CHROME_DIR"
    printf '%s' "$CHROME_DIR" | pbcopy
    step "Extension files are in: $CHROME_DIR"
    if has_chrome; then open -a "Google Chrome" "chrome://extensions" 2>/dev/null || true; fi
    cat <<EOF

  Chrome asks you to confirm developer extensions yourself. In the tab that just opened
  (or go to chrome://extensions):
    1. Turn on "Developer mode" (top right).
    2. Click "Load unpacked". Press ⌘⇧G, paste (⌘V — the path is already copied) and press Return,
       then click "Select". If Post Saver is already listed, click its ↻ reload button instead.
    3. Post Saver opens its welcome tour: pick a language, then a folder for your notes.

EOF
}

install_safari() {
    bold "Post Saver for Safari"
    has_xcode ||
        fail "Safari needs Xcode to build the extension on your Mac. Install Xcode from the App Store, open it once, then run this again."
    tag=$(latest_json | json_field tag_name || echo main)
    step "Downloading Post Saver ${tag} source…"
    if [ "$tag" = main ]; then url="https://github.com/$REPO/archive/refs/heads/main.tar.gz"
    else url="https://github.com/$REPO/archive/refs/tags/$tag.tar.gz"; fi
    curl -fsSL "$url" -o "$work/source.tar.gz"
    mkdir "$work/source"
    tar -xzf "$work/source.tar.gz" -C "$work/source" --strip-components 1
    if [ ! -x "$work/source/scripts/build-safari.sh" ]; then
        # Releases before 1.2 had no build script; use the main branch instead.
        rm -rf "$work/source" && mkdir "$work/source"
        curl -fsSL "https://github.com/$REPO/archive/refs/heads/main.tar.gz" | tar -xz -C "$work/source" --strip-components 1
    fi
    step "Building with your Apple Development certificate (takes a minute)…"
    "$work/source/scripts/build-safari.sh" "$work/built" >/dev/null ||
        fail "The Safari build failed (see the messages above). If macOS asked to let codesign use a key, choose Always Allow and run again."
    [ -d "$work/built/Post Saver.app" ] || fail "The Safari build produced no app."

    destination=/Applications
    [ -w "$destination" ] || destination="$HOME/Applications"
    mkdir -p "$destination"
    pkill -x "Post Saver" 2>/dev/null || true
    rm -rf "$destination/Post Saver.app"
    ditto "$work/built/Post Saver.app" "$destination/Post Saver.app"
    step "Installed $destination/Post Saver.app"
    open "$destination/Post Saver.app"
    cat <<EOF

  Post Saver is open and will walk you through the rest:
  language, notes folder, and turning the extension on in Safari → Settings → Extensions.

EOF
}

main() {
    # Everything below runs only after bash has read the whole script, and nothing may
    # read from stdin: with `curl … | bash` that would swallow the rest of the script.
    exec </dev/null
    local did=0
    if [ "$target" = chrome ] || [ "$target" = all ] || { [ "$target" = auto ] && has_chrome; }; then
        install_chrome; did=1
    elif [ "$target" = auto ]; then
        echo "Google Chrome not found in Applications — skipping Chrome."
    fi
    if [ "$target" = safari ] || [ "$target" = all ] || { [ "$target" = auto ] && has_xcode; }; then
        install_safari; did=1
    elif [ "$target" = auto ]; then
        echo "Xcode not found — skipping Safari. Install Xcode from the App Store, open it once, then run: … | bash -s -- safari"
    fi
    if [ "$did" = 0 ]; then
        echo "Nothing to install. Install Chrome, or Xcode for Safari, then run again."
        exit 1
    fi
    bold "Done."
}

main
