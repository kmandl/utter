import Foundation

/// Modell für das Aufräumen des Textes (Groq).
enum CleanupModel: String, CaseIterable {
    // Die früheren Llama-Modelle hat Groq am 16.08.2026 abgeschaltet.
    case quality = "openai/gpt-oss-120b"
    case volume = "openai/gpt-oss-20b"
}

enum ModelPolicy {
    /// Ausweichmodell nach einem HTTP-Fehler. Nur 429 (Limit erreicht) von `.quality` → `.volume`.
    static func fallback(afterHTTPStatus status: Int, from m: CleanupModel) -> CleanupModel? {
        if status == 429 && m == .quality { return .volume }
        return nil
    }
}
