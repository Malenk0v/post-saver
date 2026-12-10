#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
team=${1:?Usage: Tests/test-folder-access.sh TEAM_ID}
case "$team" in *[!A-Z0-9]*) exit 2 ;; esac
work=$(mktemp -d /private/tmp/post-saver-grant.XXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/first" "$work/second"
for folder in first second; do echo fixture > "$work/$folder/fixture.txt"; done
xcrun swiftc -parse-as-library Shared/Destination.swift Shared/Localized.swift Tests/FolderProbe.swift -o "$work/probe"
for role in chooser writer; do
    bundle="$work/$role.app"
    mkdir -p "$bundle/Contents/MacOS"
    cp "$work/probe" "$bundle/Contents/MacOS/probe"
    plutil -create xml1 "$bundle/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string "org.post-saver.tests.$role" "$bundle/Contents/Info.plist"
    plutil -insert CFBundlePackageType -string APPL "$bundle/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string probe "$bundle/Contents/Info.plist"
    plutil -insert CFBundleVersion -string 1 "$bundle/Contents/Info.plist"
    # Use an isolated test group. Only the chooser gets fixture access at launch.
    cp Shared/PostSaver.entitlements "$work/$role.plist"
    /usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 $team.PostSaver.Tests" "$work/$role.plist"
    if [ "$role" = chooser ]; then
        /usr/libexec/PlistBuddy -c 'Add :com.apple.security.temporary-exception.files.absolute-path.read-write array' "$work/$role.plist"
        /usr/libexec/PlistBuddy -c "Add :com.apple.security.temporary-exception.files.absolute-path.read-write:0 string $work/" "$work/$role.plist"
    fi
    codesign --force --sign "Apple Development" --entitlements "$work/$role.plist" "$bundle"
done
chooser="$work/chooser.app/Contents/MacOS/probe"
writer="$work/writer.app/Contents/MacOS/probe"
"$chooser" choose "$work/first"
"$writer" save "$work/first"
"$writer" save "$work/first"
"$chooser" refresh "$work/first"
"$chooser" choose "$work/second"
"$writer" save "$work/second"
test -s "$work/first/note.md" && test -s "$work/second/note.md"
echo "OK — sandboxed handoff, receiver restart, picker restart, destination change"
