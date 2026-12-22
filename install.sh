#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

name="ClaudeUsage"
destination="$HOME/Applications/$name.app"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

app="$staging/$name.app"
mkdir -p "$app/Contents/MacOS" "$HOME/Applications"
cp Info.plist "$app/Contents/Info.plist"

xcrun swiftc -O -wmo -swift-version 5 -parse-as-library \
    -target "$(uname -m)-apple-macos14.0" \
    -o "$app/Contents/MacOS/$name" \
    Sources/*.swift

strip -x "$app/Contents/MacOS/$name"
codesign --force --sign - "$app"

pkill -x "$name" || true
rm -rf "$destination"
mv "$app" "$destination"
open "$destination"

echo "Installed $destination"
