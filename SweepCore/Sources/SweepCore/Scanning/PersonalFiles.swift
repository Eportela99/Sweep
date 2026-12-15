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
// Spots game saves and documents inside leftovers, so the app can warn before something irreplaceable is removed.
// It goes by file and folder names only and never reads the contents.

import Foundation

// MARK: - Kinds

/// Things a person made, which can't be downloaded again like a cache can.
public enum PersonalFiles: String, Sendable, Codable, CaseIterable {
    case gameSaves
    case documents

    /// The kind in words.
    public var label: String {
        switch self {
        case .gameSaves: return "game saves"
        case .documents: return "documents"
        }
    }

    /// "game saves and documents"
    public static func describe(_ kinds: Set<PersonalFiles>) -> String {
        allCases.filter(kinds.contains).map(\.label).joined(separator: " and ")
    }

    // MARK: What to look for

    // Folder names and file endings that usually mean a saved game or a document.
    private static let saveFolders: Set<String> = ["save", "saves", "savedata", "savegame", "savegames", "savedgame", "savedgames", "savefiles"]
    private static let saveTypes: Set<String> = ["sav", "save", "savegame", "lsv"]
    private static let documentTypes: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "odt", "ods", "odp", "pdf", "rtf",
        "psd", "psb", "ai", "indd", "sketch", "afdesign", "afphoto", "blend", "logicx", "band", "prproj", "aep",
    ]

    // MARK: Checking

    /// Judges one file by its path inside a leftover. `parts` starts with the leftover's own name.
    static func kind(of parts: [String]) -> PersonalFiles? {
        guard let name = parts.last, !name.hasPrefix(".") else { return nil }
        let type = (name as NSString).pathExtension.lowercased()
        let folders = parts.dropLast().map { $0.lowercased().filter(\.isLetter) }
        if saveTypes.contains(type) || folders.contains(where: saveFolders.contains) { return .gameSaves }
        // Some documents, such as "Book.pages", can be folders, so folder types count too.
        let types = [type] + parts.dropLast().map { ($0 as NSString).pathExtension.lowercased() }
        // A sandboxed app keeps its documents in Data/Documents.
        let isInDocuments = zip(parts, parts.dropFirst()).contains { $0 == "Data" && $1 == "Documents" }
        return isInDocuments || types.contains(where: documentTypes.contains) ? .documents : nil
    }

    /// Looks through a file or folder. Nil when macOS hides any part of it.
    static func find(in path: String) -> Set<PersonalFiles>? {
        let facts = LeftoverScanner.measure(path)
        return facts.size == nil ? nil : facts.personal
    }
}
