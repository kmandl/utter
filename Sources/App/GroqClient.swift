import Foundation

enum GroqError: LocalizedError {
    case http(Int, String)
    case parse
    /// The recording is not locally readable or is empty (it will never become readable, nothing was sent).
    case unreadableFile

    var errorDescription: String? {
        switch self {
        case .http(let code, _): return L10n.t(.errHTTP, String(code))
        case .parse: return L10n.t(.errParse)
        case .unreadableFile: return L10n.t(.errGeneric)
        }
    }
}

/// Talks to the (OpenAI-compatible) Groq API: Whisper for speech→text, GPT-OSS for cleanup.
final class GroqClient {
    private let base = URL(string: "https://api.groq.com/openai/v1")!
    private let session: URLSession = {
        // Ephemeral: no cookies, no cache, nothing on disk. Fixed headers instead of the
        // system defaults (which contain the Mac's version and language info): only audio and text go out.
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": "Utter", "Accept-Language": "*"]
        // Idle timeout: how long nothing may arrive between two data packets (e.g. Wi-Fi without
        // internet). Long uploads (up to 10 minutes of audio, ~19 MB) keep going as long as data flows.
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 300   // upper limit for the whole request
        return URLSession(configuration: c)
    }()

    // MARK: Speech → Text

    /// Success: text plus the highest `no_speech_prob` of the segments used (for `FillerFilter`).
    func transcribe(fileURL: URL, apiKey: String, model: String, language: String?, prompt: String?,
                    completion: @escaping (Result<Transcript, Error>) -> Void) {
        // File unreadable or empty: dedicated error `.unreadableFile`, not `.parse` – `.parse` means
        // "2xx, but unexpected response" and counts as transient; an unreadable file never becomes readable.
        guard let audio = try? Data(contentsOf: fileURL), !audio.isEmpty else {
            completion(.failure(GroqError.unreadableFile)); return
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
        // verbose_json returns `no_speech_prob` per segment – that is how almost silent segments get dropped.
        field("response_format", "verbose_json")
        field("temperature", "0")
        if let l = language { field("language", l) }
        if let p = prompt, !p.isEmpty { field("prompt", p) }
        // WAV (live dictation, older saved recordings) or AAC/.m4a (saved recordings).
        let part = AudioUpload.formPart(forPathExtension: fileURL.pathExtension)
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(part.fileName)\"\r\nContent-Type: \(part.contentType)\r\n\r\n"
            .data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        run(req) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let json):
                if let t = Transcript.from(json: json) { completion(.success(t)) }
                else { completion(.failure(GroqError.parse)) }
            }
        }
    }

    // Filtering segments (`no_speech_prob`/`avg_logprob`): `Transcript.from(json:)` in Sources/Core.

    // MARK: Text cleanup

    /// Cleanup (`.normal`) or prompt/translate – only the system instruction differs.
    func cleanup(text: String, vocabulary: [String], mode: DictationMode,
                 target: TranslateTarget, apiKey: String, model: String,
                 completion: @escaping (Result<String, Error>) -> Void) {
        var req = URLRequest(url: base.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let payload: [String: Any] = [
            "model": model,
            "temperature": 0,
            "max_completion_tokens": 4096,   // also includes the model's (short) reasoning
            "reasoning_effort": "low",
            "include_reasoning": false,
            "messages": [
                ["role": "system", "content": ModePrompt.system(mode: mode, target: target,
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
                   (first["finish_reason"] as? String) != "length",   // truncated → prefer the raw text
                   let msg = first["message"] as? [String: Any],
                   let content = msg["content"] as? String {
                    completion(.success(TextFilter.stripWrapper(content)))
                } else {
                    completion(.failure(GroqError.parse))
                }
            }
        }
    }

    // MARK: internal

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
            // 2xx, but no JSON object (e.g. Wi-Fi login page instead of Groq) → `.parse`.
            guard let j = json else { completion(.failure(GroqError.parse)); return }
            completion(.success(j))
        }.resume()
    }
}
