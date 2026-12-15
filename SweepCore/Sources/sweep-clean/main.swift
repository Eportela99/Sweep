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
// Command-line tool that cleans one app's leftovers after asking, and can undo it.

import Foundation
import SweepCore

// MARK: - Setup

// Cleans the leftovers of one app, after asking. Files go to Sweep's holding folder and can be put back.
let usage = """
usage: sweep-clean <app name>       move one app's leftovers to the holding folder
       sweep-clean --history        list past cleanings
       sweep-clean --undo <id> [app name]
                                    put the files of a cleaning back, or only one app's
"""
let format = ByteCountFormatter()
let arguments = Array(CommandLine.arguments.dropFirst())

/// Prints one cleaning and the state of each file.
func show(_ record: RemovalRecord) {
    print("\(record.id)  \(record.date.formatted())  \(record.appNames.joined(separator: ", "))")
    for entry in record.entries {
        let personal = entry.status == .held && entry.personal?.isEmpty == false
            ? "  contains \(PersonalFiles.describe(entry.personal ?? []))" : ""
        print("    \(entry.status.rawValue)  \(entry.originalPath)\(personal)\(entry.note.map { "  (\($0))" } ?? "")")
    }
}

/// Prints a message and stops with an error code.
func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

// MARK: - Commands

do {
    switch (arguments.first, arguments.count) {
    // List past cleanings.
    case ("--history", 1):
        RemovalStore().records().forEach(show)
    // Put files back.
    case ("--undo", 2), ("--undo", 3):
        guard let id = UUID(uuidString: arguments[1]) else { fail(usage) }
        let app = arguments.count == 3 ? arguments[2] : nil
        let all = try RemovalStore().restore(id, app: app)
        let record = app.map { all.only(app: $0) } ?? all
        if record.entries.isEmpty { fail("That cleaning has nothing from “\(app ?? "")”") }
        show(record)
        if !record.held.isEmpty { exit(1) }
    // Anything else is the name of an app to clean.
    case (let name?, 1) where !name.hasPrefix("-"):
        let groups = LeftoverScanner().scan().groups.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard !groups.isEmpty else { fail("No leftovers found for “\(name)”") }
        let items = groups.flatMap(\.items)
        for item in items {
            print("\(item.size.map { format.string(fromByteCount: $0) } ?? "size hidden")  \(item.url.path)\(item.needsAdmin ? "  (needs a password)" : "")\n    \(item.reason)")
        }
        let personal = groups.reduce(into: Set<PersonalFiles>()) { $0.formUnion($1.personal) }
        if !personal.isEmpty { print("Warning: these contain \(PersonalFiles.describe(personal))") }
        print("Move these \(items.count) items to Sweep’s holding folder? [y/N] ", terminator: "")
        guard readLine()?.lowercased() == "y" else { fail("Nothing was changed") }
        let result = try Cleaner().clean(Set(items.map(\.url.path)))
        result.record.map(show)
        result.noLongerLeftovers.forEach { print("    left alone, no longer a leftover  \($0)") }
        if result.record?.failed.isEmpty != true || !result.noLongerLeftovers.isEmpty { exit(1) }
    default:
        fail(usage)
    }
} catch {
    fail(error.localizedDescription)
}
