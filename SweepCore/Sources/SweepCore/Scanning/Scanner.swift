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
// Walks through the folders in Locations, asks the Classifier about each entry and collects the answers in a
// ScanReport.
// It only reads. Nothing in this file can change or delete anything.

import Foundation

// MARK: - Scanning

/// Looks for files left by apps that are no longer installed. Only reads, never changes anything.
public struct LeftoverScanner: Sendable {
    public let locations: [ScanLocation]

    public init(locations: [ScanLocation] = ScanLocation.standard()) {
        self.locations = locations
    }

    /// Finds the installed apps, then scans.
    public func scan(progress: @Sendable (String) -> Void = { _ in }) -> ScanReport {
        progress("Finding installed apps")
        return scan(inventory: InventoryBuilder.build(), progress: progress)
    }

    /// Scans with a list of apps that is already known. Tests and the uninstaller use this one.
    public func scan(inventory: Inventory, progress: @Sendable (String) -> Void = { _ in }) -> ScanReport {
        let classifier = Classifier(inventory: inventory)
        var found: [String: (names: [String], items: [LeftoverItem])] = [:]
        var skipped: [SkippedEntry] = [], unreadable: [String] = [], unidentified: [String] = []
        let nested = Set(locations.map(\.path))

        // Look in each folder, one entry at a time.
        for location in locations {
            progress("Checking \(location.path)")
            guard FileManager.default.fileExists(atPath: location.path) else { continue }
            let entries: [String]
            do {
                entries = try FileManager.default.contentsOfDirectory(atPath: location.path)
            } catch {
                unreadable.append(location.path)
                continue
            }
            for entry in entries.sorted() {
                let path = location.path + "/" + entry
                if nested.contains(path) || path == RemovalStore.ownFolder.path || path == RemovalStore.systemFolder.path { continue }

                var verdict = classifier.classify(entry, acceptsPlainNames: location.acceptsPlainNames)
                if verdict == .unidentified, let owner = Self.containerOwner(path) {
                    verdict = classifier.classify(owner)
                }
                // Sort the entry by the classifier's answer.
                switch verdict {
                case .skip(let reason):
                    skipped.append(SkippedEntry(path: path, reason: reason))
                case .unidentified:
                    unidentified.append(path)
                // A possible leftover still has to pass a few checks that need to look at the file itself.
                case .leftover(let key, let name, var confidence, var reason):
                    if let app = inventory.app(signingContentsOf: path) {
                        skipped.append(SkippedEntry(path: path, reason: "Same developer as \(app.name)"))
                        continue
                    }
                    if let program = Self.launchProgram(path) {
                        if FileManager.default.fileExists(atPath: program) {
                            confidence = .check
                            reason = "Starts \(program), which is still on this Mac"
                        } else {
                            reason = "Starts a program that no longer exists"
                        }
                    }
                    let facts = Self.measure(path)
                    if facts.onlyBrowserLinks {
                        skipped.append(SkippedEntry(path: path, reason: "Only holds links made by other apps"))
                        continue
                    }
                    if facts.size == 0, !EntryName(entry).isIdentifier, confidence == .check {
                        skipped.append(SkippedEntry(path: path, reason: "Empty, owner unclear"))
                        continue
                    }
                    let item = LeftoverItem(
                        url: URL(fileURLWithPath: path), location: location.label, size: facts.size,
                        modified: facts.modified, confidence: confidence, reason: reason, needsAdmin: facts.needsAdmin,
                        personal: facts.personal)
                    found[key, default: ([], [])].names.append(name)
                    found[key]?.items.append(item)
                }
            }
        }

        // Turn the collected items into one group per app, largest first.
        let groups = found.map { key, value in
            // Prefer the spelling with the most capitals: "PhotoBox" over "photobox".
            let name = value.names.max { $0.filter(\.isUppercase).count < $1.filter(\.isUppercase).count } ?? key
            return LeftoverGroup(id: key, name: name, items: value.items.sorted { ($0.size ?? 0) > ($1.size ?? 0) })
        }.sorted { ($0.size, $1.name) > ($1.size, $0.name) }

        return ScanReport(groups: groups, skipped: skipped, unreadable: unreadable, unidentified: unidentified,
                          installedAppCount: inventory.installed.count)
    }

    // MARK: Looking at files

    /// Containers can have random names. This reads the real owner from a file that macOS keeps inside.
    private static func containerOwner(_ path: String) -> String? {
        let file = path + "/.com.apple.containermanagerd.metadata.plist"
        return NSDictionary(contentsOfFile: file)?["MCMMetadataIdentifier"] as? String
    }

    /// The program a startup item runs, if this is one.
    private static func launchProgram(_ path: String) -> String? {
        guard path.contains("/LaunchAgents/") || path.contains("/LaunchDaemons/"),
              let plist = NSDictionary(contentsOfFile: path) else { return nil }
        let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first
        return program.flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    /// What measuring a file can tell.
    struct Facts {
        var size: Int64? = 0
        var modified: Date?
        var needsAdmin = false
        var onlyBrowserLinks = false
        var personal: Set<PersonalFiles> = []
    }

    /// Works out size, date, owner and whether there are personal files inside.
    static func measure(_ path: String) -> Facts {
        var facts = Facts()
        let url = URL(fileURLWithPath: path)
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        facts.modified = attributes?[.modificationDate] as? Date
        facts.needsAdmin = (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value != getuid()
            || !FileManager.default.isWritableFile(atPath: (path as NSString).deletingLastPathComponent)

        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        func size(_ url: URL) -> Int64? {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        // Never follow a link: its target belongs to someone else.
        if attributes?[.type] as? FileAttributeType == .typeSymbolicLink { return facts }
        if let single = size(url) {
            facts.size = single
            if let kind = PersonalFiles.kind(of: [url.lastPathComponent]) { facts.personal = [kind] }
            return facts
        }
        guard (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil else { facts.size = nil; return facts }

        var total: Int64 = 0, files = 0, links = 0
        if let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let child as URL in walker {
                guard let bytes = size(child) else { continue }
                total += bytes
                let parts = child.pathComponents.suffix(walker.level + 1)
                if let kind = PersonalFiles.kind(of: Array(parts)) { facts.personal.insert(kind) }
                if child.lastPathComponent == ".DS_Store" { continue }
                files += 1
                if child.deletingLastPathComponent().lastPathComponent == "NativeMessagingHosts" { links += 1 }
            }
        }
        facts.size = total
        facts.onlyBrowserLinks = files > 0 && files == links
        return facts
    }
}
