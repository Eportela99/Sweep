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
// Command-line tool that prints what Sweep would find. It only reads, so it is the safest way to try out a change
// to the scanner.

import Foundation
import SweepCore

// MARK: - With --app: what uninstalling would remove

// Prints what the scanner finds. Reads only.
// With --app, prints what uninstalling an app would remove.
let format = ByteCountFormatter()
if let index = CommandLine.arguments.firstIndex(of: "--app"), index + 1 < CommandLine.arguments.count {
    let name = CommandLine.arguments[index + 1]
    let inventory = InventoryBuilder.build()
    guard let app = Uninstaller.choices(in: inventory).first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
        print("No app called “\(name)” that Sweep can uninstall")
        exit(1)
    }
    let plan = Uninstaller().plan(for: app, inventory: inventory)
    for item in [plan.bundle] + plan.files {
        let mark = item == plan.bundle || plan.suggested.contains(item.url.path) ? "x" : " "
        print("[\(mark)] \(item.size.map { format.string(fromByteCount: $0) } ?? "unknown size")  \(item.url.path)\(item.needsAdmin ? "  (admin)" : "")")
        print("        \(item.reason)\(item.personal.isEmpty ? "" : ", contains \(PersonalFiles.describe(item.personal))")")
    }
    if let blocker = plan.blocker { print("Blocked: \(blocker.text) \(blocker.uninstaller?.path ?? "")\(blocker.isHelperOff ? "\nIts uninstaller’s helper is not running, so it will probably fail" : "")") }
    if !plan.drivers.isEmpty { print("Left in place: \(plan.drivers.joined(separator: ", "))") }
    exit(0)
}

// MARK: - Without --app: all leftovers

let showSkipped = CommandLine.arguments.contains("--skipped")
let report = LeftoverScanner().scan()

for group in report.groups {
    let personal = group.personal.isEmpty ? "" : "  contains \(PersonalFiles.describe(group.personal))"
    let badge = group.confidence == .strong ? "strong" : "check "
    print("[\(badge)] \(group.name)  \(format.string(fromByteCount: group.size))\(personal)")
    for item in group.items {
        print("    \(item.size.map { format.string(fromByteCount: $0) } ?? "unknown size")  \(item.url.path)\(item.needsAdmin ? "  (admin)" : "")")
        print("        \(item.reason)")
    }
}
print("\n\(report.groups.count) apps, \(report.itemCount) items, \(format.string(fromByteCount: report.totalSize)); \(report.installedAppCount) installed apps")
if !report.unreadable.isEmpty { print("Could not open: \(report.unreadable.joined(separator: ", "))") }
if !report.unidentified.isEmpty { print("Unidentified: \(report.unidentified.count)") }
if showSkipped { for entry in report.skipped { print("skip  \(entry.path)  —  \(entry.reason)") } }
