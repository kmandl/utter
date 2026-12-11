import Foundation

/// Naming scheme and lifecycle of the saved recordings:
/// `pending-<yyyyMMdd-HHmmss>-<UUID>.m4a` (time in UTC) in `Application Support/Utter/Pending`.
/// Extension `.m4a` (AAC, compressed) or `.wav` (older versions, or when the conversion failed).
/// In Prompt/Translate mode the mode precedes the extension: `….prompt.m4a` or `….translate.wav`.
/// Names without a mode (also from older versions) count as normal mode.
enum PendingFiles {
    static let prefix = "pending-"
    /// Extension of the uncompressed recordings (default of `makeName`).
    static let suffix = ".wav"
    /// All valid extensions of saved recordings.
    static let suffixes = [".wav", ".m4a"]
    /// Saved recordings are deleted after 3 days (at startup, when opening the menu, when sending).
    static let maxAge: TimeInterval = 3 * 24 * 3600

    /// Length of `yyyyMMdd-HHmmss`.
    private static let dateLength = 15
    /// Length of a UUID as text (8-4-4-4-12).
    private static let uuidLength = 36

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }

    /// Without `mode` (or `.normal`) the previous name without a mode part is produced.
    /// `ext`: file extension without a dot, `"wav"` (default) or `"m4a"`.
    static func makeName(date: Date, uuid: UUID, mode: DictationMode = .normal, ext: String = "wav") -> String {
        prefix + formatter().string(from: date) + "-" + uuid.uuidString + infix(mode) + "." + ext
    }

    /// `""` for normal, otherwise `.prompt` / `.translate`.
    private static func infix(_ mode: DictationMode) -> String {
        mode == .normal ? "" : "." + mode.rawValue
    }

    /// Middle part `yyyyMMdd-HHmmss-<UUID>` and mode, or nil if prefix/suffix/length do not match.
    private static func parts(_ name: String) -> (middle: String, mode: DictationMode)? {
        guard name.hasPrefix(prefix), let ending = suffixes.first(where: { name.hasSuffix($0) }) else { return nil }
        var m = String(name.dropFirst(prefix.count).dropLast(ending.count))
        var mode = DictationMode.normal
        for candidate in DictationMode.allCases where candidate != .normal && m.hasSuffix(infix(candidate)) {
            m = String(m.dropLast(infix(candidate).count))
            mode = candidate
            break
        }
        guard m.count == dateLength + 1 + uuidLength else { return nil }
        return (m, mode)
    }

    /// Recording time from the file name, or nil if the name does not follow the scheme.
    static func date(fromName name: String) -> Date? {
        guard let m = parts(name)?.middle else { return nil }
        let datePart = String(m.prefix(dateLength))
        let rest = m.dropFirst(dateLength)
        guard rest.first == "-", UUID(uuidString: String(rest.dropFirst())) != nil else { return nil }
        for (i, c) in datePart.enumerated() {
            let ok = (i == 8) ? (c == "-") : (c >= "0" && c <= "9")
            if !ok { return nil }
        }
        return formatter().date(from: datePart)
    }

    static func isPendingName(_ name: String) -> Bool {
        date(fromName: name) != nil
    }

    /// Mode from the file name; old names without a mode and invalid names → `.normal`.
    static func mode(fromName name: String) -> DictationMode {
        guard isPendingName(name), let p = parts(name) else { return .normal }
        return p.mode
    }

    /// Older than `maxAge`? (Timestamps in the future do not count as expired.)
    static func isExpired(created: Date, now: Date) -> Bool {
        now.timeIntervalSince(created) > maxAge
    }

    /// Extension of the intermediate file when converting to AAC (in the Pending folder). Such names never
    /// count as a saved recording and are deleted at startup (left over after a crash).
    static let convertingSuffix = ".converting.m4a"

    /// Intermediate file for a saved WAV: `pending-…[.mode].converting.m4a`; nil if `wavName`
    /// is not a saved `.wav`.
    static func convertingName(forWav wavName: String) -> String? {
        guard isPendingName(wavName), wavName.hasSuffix(".wav") else { return nil }
        return String(wavName.dropLast(".wav".count)) + convertingSuffix
    }

    /// Only exactly the intermediate file of a valid recording name (`pending-<time>-<UUID>[.mode].converting.m4a`).
    static func isConvertingName(_ name: String) -> Bool {
        guard name.hasSuffix(convertingSuffix) else { return false }
        let wav = String(name.dropLast(convertingSuffix.count)) + ".wav"
        return isPendingName(wav)
    }

    /// AAC name for a saved WAV (same time, UUID, mode); nil if not a saved `.wav`.
    static func m4aName(forWav wavName: String) -> String? {
        guard isPendingName(wavName), wavName.hasSuffix(".wav") else { return nil }
        return String(wavName.dropLast(".wav".count)) + ".m4a"
    }

    /// Valid names only, oldest first (the fixed-width UTC date sorts chronologically as text).
    static func sortedOldestFirst(_ names: [String]) -> [String] {
        names.filter { isPendingName($0) }.sorted()
    }
}
