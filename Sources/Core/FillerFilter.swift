import Foundation

/// Erkennt Whisper-„Halluzinationen“ bei sehr kurzen, fast stillen Aufnahmen (z. B. „Thank you.“).
enum FillerFilter {
    /// Nur unterhalb dieser Aufnahmedauer (Sekunden) wird verworfen.
    static let maxDuration: TimeInterval = 2.0

    static let phrases: Set<String> = [
        "thank you", "thanks", "thank you very much",
        "danke", "vielen dank", "danke schön",
        "bye", "tschüss", "you", "okay",
    ]

    /// true nur, wenn die Aufnahme kürzer als 2 s ist UND der ganze Text (klein geschrieben,
    /// Satzzeichen/Leerraum außen entfernt, innerer Leerraum zusammengefasst) eine bekannte Floskel ist.
    static func isHallucination(_ text: String, duration: TimeInterval) -> Bool {
        guard duration < maxDuration else { return false }
        let core = text.lowercased()
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        let words = core.split(whereSeparator: { $0.isWhitespace })
        return phrases.contains(words.joined(separator: " "))
    }
}
