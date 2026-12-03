import Foundation

/// Aufbewahrte Aufnahmen, die wegen eines vorübergehenden Fehlers (offline, Groq ausgelastet …)
/// nicht verarbeitet werden konnten: `~/Library/Application Support/Utter/Pending` (nur für dich lesbar).
/// Namensschema und Ablauf stehen in `PendingFiles` (Sources/Core).
final class PendingStore {
    private let fm = FileManager.default

    var directory: URL {
        Settings.shared.supportDir.appendingPathComponent("Pending", isDirectory: true)
    }

    /// Ordner anlegen (0700) bzw. Rechte nachziehen, falls er schon existiert.
    private func ensureDirectory() throws {
        let dir = directory
        try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        // Rechte nachziehen ist nicht entscheidend: scheitert es, trotzdem aufbewahren.
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    }

    /// Verschiebt eine temporäre Aufnahme in den Pending-Ordner. Der Modus steckt im Dateinamen
    /// (`PendingFiles.mode(fromName:)`), damit sie später im selben Modus gesendet wird.
    /// - Returns: neuer Ort, oder nil, wenn das nicht ging (dann bleibt die Datei, wo sie war).
    func keep(_ url: URL, mode: DictationMode, now: Date = Date()) -> URL? {
        do {
            try ensureDirectory()
            let dest = directory.appendingPathComponent(PendingFiles.makeName(date: now, uuid: UUID(), mode: mode))
            try fm.moveItem(at: url, to: dest)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
            return dest
        } catch {
            let ns = error as NSError
            NSLog("Utter: could not keep recording (%@ %ld)", ns.domain, ns.code)
            return nil
        }
    }

    /// Aufbewahrte Aufnahmen, älteste zuerst.
    func files() -> [URL] {
        let dir = directory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        return PendingFiles.sortedOldestFirst(names).map { dir.appendingPathComponent($0) }
    }

    var count: Int { files().count }

    /// Löscht Aufnahmen, die älter als `PendingFiles.maxAge` sind (Zeit aus dem Dateinamen;
    /// Namen ohne gültige Zeit gelten nicht als aufbewahrte Aufnahme und werden nie angefasst).
    func removeExpired(now: Date = Date()) {
        let dir = directory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names {
            if let created = PendingFiles.date(fromName: name), PendingFiles.isExpired(created: created, now: now) {
                try? fm.removeItem(at: dir.appendingPathComponent(name))
            }
        }
    }

    /// Löscht genau diese Dateien (z. B. die beim Öffnen des Lösch-Dialogs vorhandenen).
    func remove(_ urls: [URL]) {
        for url in urls { try? fm.removeItem(at: url) }
    }
}
