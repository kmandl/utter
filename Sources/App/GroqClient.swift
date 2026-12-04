import Foundation

enum GroqError: LocalizedError {
    case http(Int, String)
    case parse

    var errorDescription: String? {
        switch self {
        case .http(let code, let msg): return L10n.t(.errHTTP, String(code)) + ": \(msg)"
        case .parse: return L10n.t(.errParse)
        }
    }
}

/// Spricht mit der (OpenAI-kompatiblen) Groq-API: Whisper für Sprache→Text, GPT-OSS zum Aufräumen.
final class GroqClient {
    private let base = URL(string: "https://api.groq.com/openai/v1")!
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        // Leerlauf-Zeitlimit: so lange darf zwischen zwei Datenpaketen nichts kommen (z. B. WLAN ohne
        // Internet). Lange Uploads (bis 10 Minuten Audio, ~19 MB) laufen weiter, solange Daten fließen.
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 300   // Obergrenze für die ganze Anfrage
        return URLSession(configuration: c)
    }()

    // MARK: Sprache → Text

    func transcribe(fileURL: URL, apiKey: String, model: String, language: String?, prompt: String?,
                    completion: @escaping (Result<String, Error>) -> Void) {
        // Datei nicht lesbar: eigener (Cocoa-)Fehler, kein `.parse` – `.parse` heißt „2xx, aber
        // unerwartete Antwort“ und gilt als vorübergehend; eine unlesbare Datei wird nie lesbar.
        let audio: Data
        do { audio = try Data(contentsOf: fileURL) } catch {
            completion(.failure(error)); return
        }
        var req = URLRequest(url: base.appendingPathComponent("audio/transcriptions"))
        req.httpMethod = "POST"
        let boundary = "UtterBoundary-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
                .data(using: .utf8)!)
        }
        field("model", model)
        // verbose_json liefert je Abschnitt `no_speech_prob` – damit fliegen fast stille Abschnitte raus.
        field("response_format", "verbose_json")
        field("temperature", "0")
        if let l = language { field("language", l) }
        if let p = prompt, !p.isEmpty { field("prompt", p) }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
            .data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        run(req) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let json):
                if let text = GroqClient.speechText(from: json) { completion(.success(text)) }
                else { completion(.failure(GroqError.parse)) }
            }
        }
    }

    /// Höchste `no_speech_prob`, bei der ein Abschnitt noch als Sprache gilt.
    static let maxNoSpeechProb = 0.6
    static let minAvgLogProb = -1.0

    /// Text aus einer verbose_json-Antwort: nur Abschnitte mit `no_speech_prob <= 0.6`
    /// (Abschnitte ohne diesen Wert bleiben). Ohne `segments` gilt `text`. nil = unerwartete Antwort.
    private static func speechText(from json: [String: Any]) -> String? {
        guard let segments = json["segments"] as? [[String: Any]], !segments.isEmpty else {
            return json["text"] as? String
        }
        var parts: [String] = []
        for seg in segments {
            guard let t = seg["text"] as? String else { continue }
            // Whispers eigene Regel: nur verwerfen, wenn „wahrscheinlich keine Sprache“ UND unsicher erkannt.
            // So verschwindet echte (leise/undeutliche) Sprache nicht still aus dem Text.
            if let p = (seg["no_speech_prob"] as? NSNumber)?.doubleValue, p > maxNoSpeechProb,
               let lp = (seg["avg_logprob"] as? NSNumber)?.doubleValue, lp < minAvgLogProb { continue }
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        return parts.joined(separator: " ")
    }

    // MARK: Text aufräumen

    /// Aufräumen (`.normal`) bzw. Prompt/Übersetzen – nur die System-Anweisung unterscheidet sich.
    func cleanup(text: String, appName: String?, vocabulary: [String], mode: DictationMode,
                 target: TranslateTarget, apiKey: String, model: String,
                 completion: @escaping (Result<String, Error>) -> Void) {
        var req = URLRequest(url: base.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let payload: [String: Any] = [
            "model": model,
            "temperature": 0,
            "max_completion_tokens": 4096,   // enthält auch das (kurze) Nachdenken des Modells
            "reasoning_effort": "low",
            "include_reasoning": false,
            "messages": [
                ["role": "system", "content": ModePrompt.system(mode: mode, target: target, appName: appName,
                                                               vocabulary: vocabulary)],
                ["role": "user", "content": "<transkript>\n\(text)\n</transkript>"],
            ],
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        run(req) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let json):
                if let choices = json["choices"] as? [[String: Any]],
                   let first = choices.first,
                   (first["finish_reason"] as? String) != "length",   // abgeschnitten → lieber Rohtext
                   let msg = first["message"] as? [String: Any],
                   let content = msg["content"] as? String {
                    completion(.success(TextFilter.stripWrapper(content)))
                } else {
                    completion(.failure(GroqError.parse))
                }
            }
        }
    }

    // MARK: intern

    private func run(_ req: URLRequest, completion: @escaping (Result<[String: Any], Error>) -> Void) {
        session.dataTask(with: req) { data, resp, err in
            if let err = err { completion(.failure(err)); return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            var json: [String: Any]?
            if let data = data {
                json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            }
            guard (200..<300).contains(code) else {
                let apiMsg = (json?["error"] as? [String: Any])?["message"] as? String
                let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(.failure(GroqError.http(code, apiMsg ?? raw)))
                return
            }
            // 2xx, aber kein JSON-Objekt (z. B. WLAN-Anmeldeseite statt Groq) → `.parse`.
            guard let j = json else { completion(.failure(GroqError.parse)); return }
            completion(.success(j))
        }.resume()
    }
}
