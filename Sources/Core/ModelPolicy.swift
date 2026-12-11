import Foundation

/// Model for cleaning up the text (Groq).
enum CleanupModel: String, CaseIterable {
    // Groq has retired the earlier Llama models.
    case quality = "openai/gpt-oss-120b"
    case volume = "openai/gpt-oss-20b"
}

enum ModelPolicy {
    /// Fallback model after an HTTP error. Only 429 (limit reached) from `.quality` → `.volume`.
    static func fallback(afterHTTPStatus status: Int, from m: CleanupModel) -> CleanupModel? {
        if status == 429 && m == .quality { return .volume }
        return nil
    }
}
