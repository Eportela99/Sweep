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
