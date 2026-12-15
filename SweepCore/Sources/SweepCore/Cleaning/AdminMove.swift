//    _____
//   / ___/      _____  ___  ____
//   \__ \ | /| / / _ \/ _ \/ __ \
//  ___/ / |/ |/ /  __/  __/ /_/ /
// /____/|__/|__/\___/\___/ .___/
//                       /_/
// ──────────────────────────────────────
// Developed by Enrique P.F  ·  Sweep
// Finds and removes the files deleted apps leave behind.
// https://github.com/Eportela99/Sweep
//
// Writes the script that moves system files. This is the most sensitive part of Sweep, because it runs with full
// rights.
// Keep it small, change it with care and run AdminMoveTests after every change.

import Foundation

// MARK: - Script builder

/// Builds the only script Sweep ever runs as an administrator. It moves, puts back or deletes files in one
/// holding folder that belongs to the administrator, so no other program can swap a file before it is put back.
///
/// Layout: `<root>/<record id>/<entry id>/<held name>`, next to a file called `origin` with the original path.
struct AdminMove {
    /// One file to move.
    struct Item {
        let id: Int
        let original: String
        let heldName: String
    }

    let root: URL
    let record: UUID

    /// Script that stops services and moves files into the holding folder.
    func hold(_ items: [Item], firstIsRequired: Bool) -> String {
        let daemons = items.map(\.original).filter(Self.isDaemon)
        var lines = [prelude]
        for (index, path) in daemons.enumerated() {
            lines.append("was\(index)=0; launchctl bootout system \(quote(path)) >/dev/null 2>&1 && was\(index)=1")
        }
        let moves = items.map { "hold \($0.id) \(quote($0.original)) \(quote($0.heldName))" }
        if firstIsRequired, let first = moves.first {
            lines.append("if \(first); then :\n\(moves.dropFirst().joined(separator: "\n"))\nfi")
        } else {
            lines.append(contentsOf: moves)
        }
        // A service whose file could not be moved goes back to work.
        for (index, path) in daemons.enumerated() {
            lines.append("[ $was\(index) = 1 ] && [ -e \(quote(path)) ] && launchctl bootstrap system \(quote(path)) >/dev/null 2>&1")
        }
        return finish(lines)
    }

    /// Script that puts files back and starts their services again.
    func restore(_ items: [Item]) -> String {
        var lines = [prelude] + items.map { "give \($0.id) \(quote($0.original)) \(quote($0.heldName))" }
        // Only now, because a service may need other files from the same list.
        for item in items where Self.isDaemon(item.original) {
            lines.append("[ -e \"$rec/\(item.id)\" ] || launchctl bootstrap system \(quote(item.original)) >/dev/null 2>&1")
        }
        return finish(lines)
    }

    /// Script that deletes held files for good.
    func delete(_ items: [Item]) -> String {
        finish([prelude] + items.map { "drop \($0.id)" })
    }

    /// Reads the script's answers: nil for an entry that worked, otherwise what went wrong.
    static func answers(_ output: String) -> [Int: String?] {
        var result: [Int: String?] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let id = Int(parts[0]) else { continue }
            result.updateValue(parts[1] == "ok" ? nil : String(parts[1]), forKey: id)
        }
        return result
    }

    /// Whether a file describes a background service.
    private static func isDaemon(_ path: String) -> Bool {
        path.hasPrefix("/Library/LaunchDaemons/") && path.hasSuffix(".plist")
    }

    /// Joins the lines and tidies up the empty folder.
    private func finish(_ lines: [String]) -> String {
        (lines + ["rmdir \"$rec\" 2>/dev/null", "exit 0"]).joined(separator: "\n")
    }

    /// Wraps text in quotes so the shell reads it as plain text, never as a command.
    private func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The start of every script: safety checks, then the small functions hold, give and drop.
    private var prelude: String {
        """
        PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH; umask 022
        own=\(quote(root.deletingLastPathComponent().path)); store=\(quote(root.path)); rec="$store/\(record.uuidString)"
        me=$(id -u)
        # Every folder on the way must be real and belong to the administrator.
        for d in "$own" "$store" "$rec"; do
          [ -e "$d" ] || [ -L "$d" ] || mkdir -m 755 "$d"
          if [ -L "$d" ] || [ ! -d "$d" ] || [ "$(stat -f %u "$d")" != "$me" ]; then
            echo "Sweep’s holding folder is not safe to use: $d" >&2; exit 1
          fi
        done
        say() { printf '%s\\t%s\\n' "$1" "$(printf '%s' "$2" | tr '\\n\\t' '  ')"; }
        there() { [ -e "$1" ] || [ -L "$1" ]; }
        # False when a link would lead the move somewhere else.
        straight() { [ "$(cd "$1" 2>/dev/null && pwd -P)" = "$1" ]; }
        hold() {
          d="$rec/$1"
          straight "$(dirname "$2")" || { say "$1" "Its folder is missing or is a link"; return 1; }
          there "$2" || { say "$1" "It is no longer there"; return 1; }
          mkdir "$d" && printf '%s' "$2" > "$d/origin" || { say "$1" "Could not prepare the holding folder"; return 1; }
          if e=$(mv -n "$2" "$d/$3" 2>&1) && there "$d/$3"; then say "$1" ok; return 0; fi
          rm -f "$d/origin"; rmdir "$d" 2>/dev/null
          say "$1" "${e:-Could not be moved}"; return 1
        }
        give() {
          d="$rec/$1"
          [ "$(cat "$d/origin" 2>/dev/null)" = "$2" ] || { say "$1" "This file did not come from that place"; return 1; }
          there "$2" && { say "$1" "Something new is already in its place"; return 1; }
          straight "$(dirname "$2")" || { say "$1" "Its folder is missing or is a link"; return 1; }
          if e=$(mv -n "$d/$3" "$2" 2>&1) && there "$2"; then rm -f "$d/origin"; rmdir "$d" 2>/dev/null; say "$1" ok; return 0; fi
          say "$1" "${e:-Could not be moved}"; return 1
        }
        drop() {
          d="$rec/$1"
          if e=$(rm -rf "$d" 2>&1) && ! there "$d"; then say "$1" ok; else say "$1" "${e:-Could not be deleted}"; fi
        }
        """
    }
}
