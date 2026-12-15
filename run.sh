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
# Runs the newest Sweep straight from GitHub, without installing it.
#
#   curl -fsSL https://raw.githubusercontent.com/Eportela99/Sweep/main/run.sh | bash
#
# The app lives in a temporary folder and is deleted when you quit it. Files you clean stay in
# Sweep's holding folder, so you can still undo the next time you run or install Sweep.

set -euo pipefail

stop() { echo "Sweep did not start: $1" >&2; exit 1; }

# Everything is in one function, so a download that stops halfway runs nothing.
main() {
    local release="https://github.com/Eportela99/Sweep/releases/latest/download"

    [ "$(uname)" = "Darwin" ] || stop "it only works on a Mac."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || stop "it needs macOS 13 or later."
    # Two copies would work on the same History at once.
    if pgrep -qx Sweep; then stop "another copy is already open."; fi

    # Not local, because the cleanup below still needs them after this function ends.
    app_id=""
    work="$(mktemp -d)"
    # However this ends, close Sweep before deleting its files.
    trap 'if [ -n "$app_id" ]; then kill "$app_id" 2>/dev/null || true; wait "$app_id" 2>/dev/null || true; fi; rm -rf "$work"' EXIT
    trap 'exit 130' INT TERM HUP

    echo "Getting Sweep from GitHub..."
    curl -fsSL "$release/Sweep.zip" -o "$work/Sweep.zip" || stop "the download failed."
    curl -fsSL "$release/Sweep.zip.sha256" -o "$work/Sweep.zip.sha256" || stop "the download failed."

    # Check that the file arrived complete and that the app inside is unchanged.
    (cd "$work" && shasum -a 256 -c Sweep.zip.sha256 >/dev/null 2>&1) || stop "the download is damaged. Try again."
    ditto -x -k "$work/Sweep.zip" "$work"
    codesign --verify --strict "$work/Sweep.app" 2>/dev/null || stop "the app is damaged. Try again."

    echo "Sweep is open. Keep this window open until you quit Sweep."
    "$work/Sweep.app/Contents/MacOS/Sweep" </dev/null >/dev/null 2>&1 &
    app_id=$!
    # It starts behind Terminal. Opening an app that already runs only brings it to the front.
    sleep 2
    if kill -0 "$app_id" 2>/dev/null; then open "$work/Sweep.app" 2>/dev/null || true; fi
    wait "$app_id" || true
    app_id=""
    echo "Sweep is closed, and the temporary app was deleted."
}

main
