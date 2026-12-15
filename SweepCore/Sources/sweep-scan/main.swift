import Foundation
import SweepCore

// Prints what the scanner finds. Reads only.
let showSkipped = CommandLine.arguments.contains("--skipped")
let report = LeftoverScanner().scan()
let format = ByteCountFormatter()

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
