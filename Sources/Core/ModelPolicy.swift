import Foundation

/// Modell für das Aufräumen des Textes (Groq).
enum CleanupModel: String, CaseIterable {
    case quality = "llama-3.3-70b-versatile"
    case volume = "llama-3.1-8b-instant"
}

enum ModelPolicy {
    /// Ausweichmodell nach einem HTTP-Fehler. Nur 429 (Limit erreicht) von `.quality` → `.volume`.
    static func fallback(afterHTTPStatus status: Int, from m: CleanupModel) -> CleanupModel? {
        if status == 429 && m == .quality { return .volume }
        return nil
    }
}
