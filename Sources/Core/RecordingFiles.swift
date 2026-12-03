import Foundation

/// Namensschema der temporären Aufnahmen: `utter-<UUID>.wav` im temporären Ordner.
enum RecordingFiles {
    static let prefix = "utter-"
    static let suffix = ".wav"

    static func fileName(id: UUID = UUID()) -> String { prefix + id.uuidString + suffix }

    /// Gehört eine Datei zu Utter (übrig gebliebene Aufnahme, die gelöscht werden darf)?
    static func isRecording(_ name: String) -> Bool {
        name.count > prefix.count + suffix.count && name.hasPrefix(prefix) && name.hasSuffix(suffix)
    }
}
