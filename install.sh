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
# Installs the newest Sweep from GitHub, or updates the copy that is already there.
#
#   curl -fsSL https://raw.githubusercontent.com/Eportela99/Sweep/main/install.sh | bash
#
# It needs no password and changes nothing except Sweep.app.

set -euo pipefail

stop() { echo "Sweep was not installed: $1" >&2; exit 1; }

# Everything is in one function, so a download that stops halfway runs nothing.
main() {
    local release="https://github.com/Eportela99/Sweep/releases/latest/download"

    [ "$(uname)" = "Darwin" ] || stop "it only works on a Mac."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || stop "it needs macOS 13 or later."

    # Use your own Applications folder when the shared one is not yours to change.
    local folder="${SWEEP_FOLDER:-/Applications}"
    if [ -z "${SWEEP_FOLDER:-}" ]; then
        if [ ! -w /Applications ] || { [ -e /Applications/Sweep.app ] && [ ! -w /Applications/Sweep.app ]; }; then
            folder="$HOME/Applications"
        fi
    fi
    local app="$folder/Sweep.app"
    if pgrep -qf "^$app/Contents/MacOS/Sweep"; then stop "it is open. Quit Sweep and try again."; fi

    # Not local, because the cleanup below still needs it after this function ends.
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    echo "Downloading Sweep..."
    curl -fsSL "$release/Sweep.zip" -o "$work/Sweep.zip" || stop "the download failed."
    curl -fsSL "$release/Sweep.zip.sha256" -o "$work/Sweep.zip.sha256" || stop "the download failed."

    # Check that the file arrived complete and that the app inside is unchanged.
    (cd "$work" && shasum -a 256 -c Sweep.zip.sha256 >/dev/null 2>&1) || stop "the download is damaged. Try again."
    ditto -x -k "$work/Sweep.zip" "$work/new"
    codesign --verify --strict "$work/new/Sweep.app" 2>/dev/null || stop "the app is damaged. Try again."

    # Set the old copy aside first, and put it back if the new one can't be placed.
    mkdir -p "$folder"
    if [ -e "$app" ]; then mv "$app" "$work/old.app"; fi
    if ! ditto "$work/new/Sweep.app" "$app"; then
        rm -rf "$app"
        if [ -e "$work/old.app" ]; then mv "$work/old.app" "$app"; fi
        stop "it could not be copied to $folder."
    fi

    echo "Sweep is installed in $folder."
    if [ -z "${SWEEP_NO_OPEN:-}" ]; then open "$app"; fi
}

main
