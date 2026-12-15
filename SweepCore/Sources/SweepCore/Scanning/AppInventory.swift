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
// Finds every app on this Mac and reads who made it. It is the first step of each scan: Sweep must know what is
// installed before it can say what is left over.

import AppKit
import Security

// MARK: - Collecting apps

/// Finds the apps on this Mac.
public enum InventoryBuilder {
    /// Looks in the Applications folders, then at running apps, then asks Spotlight for copies elsewhere.
    public static func build(home: String = NSHomeDirectory()) -> Inventory {
        let roots = ["/Applications", home + "/Applications", "/System/Applications"]
        var apps: [KnownApp] = []
        var seen = Set<String>()
        for root in roots {
            for url in bundles(in: URL(fileURLWithPath: root), depth: 3) where seen.insert(url.path).inserted {
                if let app = read(url, installed: true) { apps.append(app) }
            }
        }
        // Anything running right now is in use, wherever it was opened from. That includes Sweep itself.
        for url in NSWorkspace.shared.runningApplications.compactMap(\.bundleURL)
        where url.pathExtension == "app" && !url.path.hasPrefix("/System/") && seen.insert(url.path).inserted {
            if let app = read(url, installed: true) { apps.append(app) }
        }
        for path in spotlightApps() where !path.hasPrefix("/System/") && seen.insert(path).inserted {
            // Skip helpers inside an app that was already read.
            if roots.contains(where: { path.hasPrefix($0 + "/") }) { continue }
            // An uninstalled app that Sweep still holds is not on this Mac any more.
            if [RemovalStore.ownFolder, RemovalStore.systemFolder].contains(where: { path.hasPrefix($0.path + "/") }) { continue }
            // Windows apps that Parallels lists here are not Mac apps.
            if path.contains(" (Parallels)/") { continue }
            // Games that Steam installs live in its own folder, and that is their proper home.
            let isSteamGame = path.contains("/steamapps/common/")
            if let app = read(URL(fileURLWithPath: path), installed: isSteamGame) { apps.append(app) }
        }
        return Inventory(apps: apps, systemNames: systemNames(), toolNames: toolNames(home: home))
    }

    /// Finds apps in a folder and its subfolders, down to a set depth.
    static func bundles(in folder: URL, depth: Int) -> [URL] {
        guard depth > 0, let children = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        return children.flatMap { child -> [URL] in
            if child.pathExtension == "app" { return [child] }
            let isFolder = (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            return isFolder ? bundles(in: child, depth: depth - 1) : []
        }
    }

    // MARK: Reading one app

    /// Returns nil for an empty shell, such as a game folder that Steam left after uninstalling.
    static func read(_ url: URL, installed: Bool) -> KnownApp? {
        let name = url.deletingPathExtension().lastPathComponent
        // iPhone and iPad apps keep the real bundle behind a link.
        let wrapped = url.appendingPathComponent("WrappedBundle")
        let bundle = FileManager.default.fileExists(atPath: wrapped.path) ? wrapped.resolvingSymlinksInPath() : url

        let info = infoPlist(of: bundle)
        if info == nil, programs(in: bundle).isEmpty { return nil }
        var ids: [String] = []
        if let id = info?["CFBundleIdentifier"] as? String { ids.append(id) }
        if ids.first?.hasPrefix("com.apple.") != true {
            ids.append(contentsOf: nestedIdentifiers(in: bundle, depth: 7).filter { !$0.hasPrefix("com.apple.") })
        }
        let signature = signature(of: bundle)
        return KnownApp(name: name, path: url.path, identifiers: ids,
                        executable: info?["CFBundleExecutable"] as? String,
                        teamID: signature.team, appGroups: signature.groups, isInstalled: installed)
    }

    /// Reads an app's Info.plist, the file that holds its name and identifier.
    private static func infoPlist(of bundle: URL) -> [String: Any]? {
        for path in ["Contents/Info.plist", "Info.plist", "Resources/Info.plist"] {
            if let data = try? Data(contentsOf: bundle.appendingPathComponent(path)),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                return plist
            }
        }
        return nil
    }

    /// Kinds of helpers that live inside an app.
    private static let nestedKinds: Set<String> = ["app", "appex", "xpc", "systemextension", "plugin", "prefPane"]

    /// Collects the identifiers of helpers inside an app, because they leave files under their own names.
    private static func nestedIdentifiers(in folder: URL, depth: Int) -> [String] {
        guard depth > 0, let children = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return [] }
        var found: [String] = []
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true,
                  !["lproj", "bundle"].contains(child.pathExtension) else { continue }
            if nestedKinds.contains(child.pathExtension), let id = infoPlist(of: child)?["CFBundleIdentifier"] as? String {
                found.append(id)
            }
            found.append(contentsOf: nestedIdentifiers(in: child, depth: depth - 1))
        }
        return found
    }

    /// Names of the programs inside an app.
    private static func programs(in bundle: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: bundle.appendingPathComponent("Contents/MacOS").path)) ?? []
    }

    /// Reads the app's signature: the developer's team ID and the shared folders it declares.
    private static func signature(of bundle: URL) -> (team: String?, groups: [String]) {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return (nil, []) }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let details = info as? [String: Any] else { return (nil, []) }
        let entitlements = details[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return (details[kSecCodeInfoTeamIdentifier as String] as? String,
                entitlements?["com.apple.security.application-groups"] as? [String] ?? [])
    }

    // MARK: Other things on this Mac

    /// Asks Spotlight for every app, wherever it is.
    private static func spotlightApps() -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["kMDItemContentType == 'com.apple.application-bundle'"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    /// Names of macOS background programs, which keep files under plain names.
    private static func systemNames() -> Set<String> {
        var names = Set<String>()
        for folder in ["/usr/libexec", "/usr/bin", "/usr/sbin", "/System/Library/CoreServices",
                       "/System/Library/PrivateFrameworks", "/System/Library/Frameworks",
                       "/System/Library/LaunchAgents", "/System/Library/LaunchDaemons"] {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                var name = (item as NSString).deletingPathExtension
                if name.hasPrefix("com.apple.") { name.removeFirst("com.apple.".count) }
                names.insert(name)
            }
        }
        for folder in ["/System/Library/LaunchAgents", "/System/Library/LaunchDaemons"] {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                guard let plist = NSDictionary(contentsOfFile: folder + "/" + item) else { continue }
                let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first
                if let program { names.insert((program as NSString).lastPathComponent) }
            }
        }
        return names
    }

    /// Names of command-line tools, such as those from Homebrew.
    private static func toolNames(home: String) -> Set<String> {
        let folders = ["/opt/homebrew/bin", "/opt/homebrew/Cellar", "/opt/homebrew/Caskroom",
                       "/usr/local/bin", "/usr/local/Cellar", "/usr/local/Caskroom", "/opt/local/bin",
                       home + "/.local/bin", home + "/.config"]
        return Set(folders.flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] })
    }
}
