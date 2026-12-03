import Foundation

/// Namensschema und Ablauf der aufbewahrten Aufnahmen:
/// `pending-<yyyyMMdd-HHmmss>-<UUID>.wav` (Zeit in UTC) in `Application Support/Utter/Pending`.
/// Im Prompt-/Übersetzen-Modus steht der Modus vor der Endung: `….prompt.wav` bzw. `….translate.wav`.
/// Namen ohne Modus (auch aus älteren Versionen) gelten als Normalmodus.
enum PendingFiles {
    static let prefix = "pending-"
    static let suffix = ".wav"
    /// Nach 7 Tagen werden aufbewahrte Aufnahmen beim Start gelöscht.
    static let maxAge: TimeInterval = 7 * 24 * 3600

    /// Länge von `yyyyMMdd-HHmmss`.
    private static let dateLength = 15
    /// Länge einer UUID als Text (8-4-4-4-12).
    private static let uuidLength = 36

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }

    /// Ohne `mode` (bzw. `.normal`) entsteht der bisherige Name ohne Modus-Teil.
    static func makeName(date: Date, uuid: UUID, mode: DictationMode = .normal) -> String {
        prefix + formatter().string(from: date) + "-" + uuid.uuidString + infix(mode) + suffix
    }

    /// `""` für Normal, sonst `.prompt` / `.translate`.
    private static func infix(_ mode: DictationMode) -> String {
        mode == .normal ? "" : "." + mode.rawValue
    }

    /// Mittelteil `yyyyMMdd-HHmmss-<UUID>` und Modus, oder nil, wenn Präfix/Suffix/Länge nicht passen.
    private static func parts(_ name: String) -> (middle: String, mode: DictationMode)? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        var m = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        var mode = DictationMode.normal
        for candidate in DictationMode.allCases where candidate != .normal && m.hasSuffix(infix(candidate)) {
            m = String(m.dropLast(infix(candidate).count))
            mode = candidate
            break
        }
        guard m.count == dateLength + 1 + uuidLength else { return nil }
        return (m, mode)
    }

    /// Aufnahmezeit aus dem Dateinamen, oder nil, wenn der Name nicht dem Schema entspricht.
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

    /// Modus aus dem Dateinamen; alte Namen ohne Modus und ungültige Namen → `.normal`.
    static func mode(fromName name: String) -> DictationMode {
        guard isPendingName(name), let p = parts(name) else { return .normal }
        return p.mode
    }

    /// Älter als `maxAge`? (Zeitstempel in der Zukunft gelten nicht als abgelaufen.)
    static func isExpired(created: Date, now: Date) -> Bool {
        now.timeIntervalSince(created) > maxAge
    }

    /// Nur gültige Namen, älteste zuerst (das UTC-Datum fester Breite sortiert als Text chronologisch).
    static func sortedOldestFirst(_ names: [String]) -> [String] {
        names.filter { isPendingName($0) }.sorted()
    }
}
