import Foundation

enum TextFilter {
    /// Typische Whisper-„Halluzinationen“ bei Stille (stammen aus Untertitel-Trainingsdaten).
    private static let hallucinations = [
        "untertitel im auftrag des zdf",
        "untertitelung im auftrag des zdf",
        "untertitel der amara.org-community",
        "amara.org",
        "untertitel von stephanie geiges",
        "thank you for watching",
        "thanks for watching",
    ]

    /// Säubert das rohe Whisper-Ergebnis. Leerer String = verwerfen.
    static func clean(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = t.lowercased()
        for h in hallucinations where low.contains(h) && t.count < h.count + 30 {
            return ""
        }
        let core = low.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        return core.isEmpty ? "" : t
    }

    /// Schutz davor, dass das Sprachmodell „antwortet“ statt aufzuräumen.
    static func plausible(cleaned: String, raw: String) -> Bool {
        let c = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return !c.isEmpty && c.count <= raw.count * 2 + 40
    }

    static func stripWrapper(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<transkript>", with: "")
            .replacingOccurrences(of: "</transkript>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(Character, Character)] = [("\"", "\""), ("„", "“"), ("“", "”")]
        for (open, close) in pairs where t.count >= 2 && t.first == open && t.last == close {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }
}
