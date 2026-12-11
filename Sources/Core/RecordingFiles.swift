import Foundation

/// Naming scheme of the temporary recordings: `utter-<UUID>.wav` in the temp folder.
/// `.m4a` is only still recognized as a leftover of older versions (conversion happens in the Pending folder).
enum RecordingFiles {
    static let prefix = "utter-"
    static let suffix = ".wav"
    /// Extensions that count as a leftover recording during cleanup.
    static let leftoverSuffixes = [".wav", ".m4a"]

    static func fileName(id: UUID = UUID()) -> String { prefix + id.uuidString + suffix }

    /// Does a file belong to Utter (leftover recording that may be deleted)?
    /// Only exactly `utter-<UUID>.wav` or `.m4a` – the way Utter names them itself. Everything else in the
    /// temp folder (including other files that happen to start with "utter-") is never touched.
    static func isRecording(_ name: String) -> Bool {
        guard name.hasPrefix(prefix), let ending = leftoverSuffixes.first(where: { name.hasSuffix($0) }) else {
            return false
        }
        let middle = String(name.dropFirst(prefix.count).dropLast(ending.count))
        return UUID(uuidString: middle) != nil
    }
}
