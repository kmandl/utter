import Foundation

/// Result of a transcription: text and, if Whisper provides it, the highest `no_speech_prob`
/// of the segments used (probability of "no speech").
struct Transcript: Equatable {
    let text: String
    let noSpeechProb: Double?

    /// Highest `no_speech_prob` at which a segment still counts as speech (together with `minAvgLogProb`).
    static let maxNoSpeechProb = 0.6
    static let minAvgLogProb = -1.0

    /// From a verbose_json response: only segments that are not "probably no speech AND recognized with low
    /// confidence" (Whisper's own rule: `no_speech_prob > 0.6` and `avg_logprob < -1`); segments without
    /// these values are kept. Without `segments`, `text` is used. nil = unexpected response.
    static func from(json: [String: Any]) -> Transcript? {
        guard let segments = json["segments"] as? [[String: Any]], !segments.isEmpty else {
            guard let text = json["text"] as? String else { return nil }
            return Transcript(text: text, noSpeechProb: nil)
        }
        var parts: [String] = []
        var maxProb: Double?
        for seg in segments {
            guard let t = seg["text"] as? String else { continue }
            let prob = (seg["no_speech_prob"] as? NSNumber)?.doubleValue
            // This way genuine (quiet/unclear) speech does not silently vanish from the text.
            if let p = prob, p > maxNoSpeechProb,
               let lp = (seg["avg_logprob"] as? NSNumber)?.doubleValue, lp < minAvgLogProb { continue }
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            parts.append(trimmed)
            if let p = prob { maxProb = max(maxProb ?? p, p) }
        }
        return Transcript(text: parts.joined(separator: " "), noSpeechProb: maxProb)
    }
}

/// Detects Whisper "hallucinations" on very short, almost silent recordings (e.g. "Thank you.").
enum FillerFilter {
    /// Only below this recording duration (seconds) is the text discarded.
    static let maxDuration: TimeInterval = 2.0
    /// Highest level (`Recorder.peak`, 0…1) of a "quiet" recording. From 0.1 on something counts as heard,
    /// normal speech is usually well above 0.4.
    static let quietPeak: Float = 0.3
    /// From this `no_speech_prob` on, Whisper itself considers the segment more likely to be silence.
    static let noSpeechThreshold = 0.3

    static let phrases: Set<String> = [
        "thank you", "thanks", "thank you very much",
        "danke", "vielen dank", "danke schön",
        "bye", "tschüss", "you", "okay",
    ]

    /// true only if
    /// - the recording is shorter than 2 s,
    /// - the whole text (lowercased, punctuation/whitespace trimmed at the edges, inner whitespace
    ///   collapsed) is a known stock phrase, AND
    /// - the recording was quiet (`peak` < `quietPeak`) OR Whisper reports `noSpeechProb` > 0.3.
    /// Unknown level and unknown probability (nil) do not count as silent: that way a genuine
    /// "Okay." / "Thanks!" is kept.
    static func isHallucination(_ text: String, duration: TimeInterval, peak: Float?,
                                noSpeechProb: Double?) -> Bool {
        guard duration < maxDuration else { return false }
        let core = text.lowercased()
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        let words = core.split(whereSeparator: { $0.isWhitespace })
        guard phrases.contains(words.joined(separator: " ")) else { return false }
        let quiet = peak.map { $0 < quietPeak } ?? false
        let noSpeech = noSpeechProb.map { $0 > noSpeechThreshold } ?? false
        return quiet || noSpeech
    }
}
