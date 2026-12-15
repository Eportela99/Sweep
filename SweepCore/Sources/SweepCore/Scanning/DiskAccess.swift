import Foundation

public enum DiskAccess {
    /// Whether macOS lets this app read protected folders. The probe file exists on every Mac.
    public static var isGranted: Bool {
        guard let handle = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") else { return false }
        try? handle.close()
        return true
    }
}
