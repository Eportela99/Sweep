import Foundation

/// Runs a shell script as an administrator. macOS asks for the password itself: Sweep never sees it.
public struct AdminShell: Sendable {
    /// Takes the script and the text to show above the password field. Returns what the script printed.
    let run: @Sendable (_ script: String, _ prompt: String) throws -> String

    struct Cancelled: LocalizedError {
        var errorDescription: String? { "No administrator password was given. Nothing was changed." }
    }

    struct Failed: LocalizedError {
        let errorDescription: String?
    }

    public static let system = AdminShell { try osascript($0, prompt: $1, asAdmin: true) }

    /// The script travels as an argument, so nothing is left on disk that another program could change first.
    static func osascript(_ script: String, prompt: String, asAdmin: Bool) throws -> String {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let privileges = asAdmin ? " with prompt (item 2 of argv) with administrator privileges" : ""
        process.arguments = ["-e", "on run argv", "-e", "do shell script (item 1 of argv)\(privileges) without altering line endings",
                             "-e", "end run", script, prompt]
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let problem = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus == 0 { return text }
        if problem.contains("(-128)") { throw Cancelled() }
        throw Failed(errorDescription: problem.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Builds the only script Sweep ever runs as an administrator. It moves, puts back or deletes files in one
/// holding folder that belongs to the administrator, so no other program can swap a file before it is put back.
///
/// Layout: `<root>/<record id>/<entry id>/<held name>`, next to a file called `origin` with the original path.
struct AdminMove {
    struct Item {
        let id: Int
        let original: String
        let heldName: String
    }

    let root: URL
    let record: UUID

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

    func restore(_ items: [Item]) -> String {
        var lines = [prelude] + items.map { "give \($0.id) \(quote($0.original)) \(quote($0.heldName))" }
        // Only now, because a service may need other files from the same list.
        for item in items where Self.isDaemon(item.original) {
            lines.append("[ -e \"$rec/\(item.id)\" ] || launchctl bootstrap system \(quote(item.original)) >/dev/null 2>&1")
        }
        return finish(lines)
    }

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

    private static func isDaemon(_ path: String) -> Bool {
        path.hasPrefix("/Library/LaunchDaemons/") && path.hasSuffix(".plist")
    }

    private func finish(_ lines: [String]) -> String {
        (lines + ["rmdir \"$rec\" 2>/dev/null", "exit 0"]).joined(separator: "\n")
    }

    private func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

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

/// Startup items of the signed-in person. These need no password.
enum LaunchAgents {
    static func filter(_ paths: [String]) -> [String] {
        let folders = ["/Library/LaunchAgents/", NSHomeDirectory() + "/Library/LaunchAgents/"]
        return paths.filter { path in path.hasSuffix(".plist") && folders.contains { path.hasPrefix($0) } }
    }

    /// Returns the ones that were running and have stopped.
    static func stop(_ paths: [String]) -> [String] { filter(paths).filter { launchctl("bootout", $0) } }

    /// Starts items whose file is in place.
    static func start(_ paths: [String]) {
        for path in filter(paths) where FileManager.default.fileExists(atPath: path) { _ = launchctl("bootstrap", path) }
    }

    private static func launchctl(_ verb: String, _ path: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = [verb, "gui/\(getuid())", path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
