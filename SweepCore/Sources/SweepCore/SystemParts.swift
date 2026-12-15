import Foundation

/// Parts of an app that are built into macOS and must not simply be moved away.
public struct UninstallBlocker: Sendable, Hashable {
    public let text: String
    /// The developer's own uninstaller, when there is one.
    public let uninstaller: URL?
}

enum SystemParts {
    static func blocker(for app: KnownApp, files: [LeftoverItem]) -> UninstallBlocker? {
        if !bundles(of: app, in: "/Library/Security/SecurityAgentPlugins").isEmpty {
            let own = uninstaller(files: files)
            return UninstallBlocker(
                text: "\(app.name) adds a part to the login screen, so it needs its own uninstaller"
                    + (own == nil ? ". Look for one in the app or on the developer’s site." : ".")
                    + " Scan for leftovers afterwards.",
                uninstaller: own)
        }
        if hasActiveSystemExtension(app) {
            return UninstallBlocker(
                text: "\(app.name) has a system extension that macOS only removes when you move the app to the Trash in Finder. Scan for leftovers afterwards.",
                uninstaller: nil)
        }
        return nil
    }

    /// Drivers that Sweep leaves in place.
    static func drivers(of app: KnownApp) -> [String] {
        ["/Library/Audio/Plug-Ins/HAL", "/Library/Extensions"].flatMap { bundles(of: app, in: $0) }
    }

    /// Bundles in a folder that the app's developer made.
    static func bundles(of app: KnownApp, in folder: String) -> [String] {
        let vendors = Set(app.identifiers.prefix(1).compactMap(Names.vendorPrefix)).subtracting(Rules.sharedNamespaces)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).map { folder + "/" + $0 }.filter { path in
            guard let part = InventoryBuilder.read(URL(fileURLWithPath: path), installed: false) else { return false }
            if let team = part.teamID, team == app.teamID { return true }
            return part.identifiers.first.flatMap(Names.vendorPrefix).map(vendors.contains) ?? false
        }
    }

    private static func hasActiveSystemExtension(_ app: KnownApp) -> Bool {
        let database = NSDictionary(contentsOfFile: "/Library/SystemExtensions/db.plist")
        let extensions = database?["extensions"] as? [[String: Any]] ?? []
        return extensions.contains { entry in
            guard let id = entry["identifier"] as? String, app.identifiers.contains(id) else { return false }
            return (entry["state"] as? String)?.hasPrefix("activated") ?? true
        }
    }

    private static func uninstaller(files: [LeftoverItem]) -> URL? {
        files.filter { $0.url.path.contains("/Application Support/") }
            .flatMap { InventoryBuilder.bundles(in: $0.url, depth: 2) }
            .first { $0.lastPathComponent.lowercased().contains("uninstall") }
    }
}
