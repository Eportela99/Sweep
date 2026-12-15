#!/bin/bash
#    _____
#   / ___/      _____  ___  ____
#   \__ \ | /| / / _ \/ _ \/ __ \
#  ___/ / |/ |/ /  __/  __/ /_/ /
# /____/|__/|__/\___/\___/ .___/
#                       /_/
# ──────────────────────────────────────
# Developed by Enrique P.F  ·  Sweep
# Finds and removes the files deleted apps leave behind.
# https://github.com/Eportela99/Sweep
#
# Builds Sweep and packs it as Sweep.zip, ready to upload to a GitHub release.
# Run it from anywhere:  scripts/package.sh
# The version comes from MARKETING_VERSION in the Xcode project.

set -euo pipefail
cd "$(dirname "$0")/.."

# Build outside Documents: synced folders add hidden data that breaks signing.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# The prefix map keeps this Mac's folder names out of the public app.
xcodebuild -project Sweep.xcodeproj -scheme Sweep -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$work/build" \
    OTHER_SWIFT_FLAGS="\$(inherited) -file-prefix-map $PWD=. -file-prefix-map $work=." build -quiet
app="$work/build/Build/Products/Release/Sweep.app"
codesign --verify --strict "$app"

mkdir -p build
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" build/Sweep.zip
(cd build && shasum -a 256 Sweep.zip > Sweep.zip.sha256)

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
echo "Packed Sweep $version in build/. To publish it, commit and push, then run:"
echo "gh release create v$version build/Sweep.zip build/Sweep.zip.sha256 --title \"Sweep $version\" --generate-notes"
