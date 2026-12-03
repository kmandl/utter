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

/// Spricht mit der (OpenAI-kompatiblen) Groq-API: Whisper für Sprache→Text, Llama zum Aufräumen.
final class GroqClient {
    private let base = URL(string: "https://api.groq.com/openai/v1")!
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 120   // Uploads bis 10 Minuten Audio (~19 MB)
        c.timeoutIntervalForResource = 300
        return URLSession(configuration: c)
    }()

    // MARK: Sprache → Text

    func transcribe(fileURL: URL, apiKey: String, model: String, language: String?, prompt: String?,
                    completion: @escaping (Result<String, Error>) -> Void) {
        guard let audio = try? Data(contentsOf: fileURL) else {
            completion(.failure(GroqError.parse)); return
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
        field("response_format", "json")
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
                if let text = json["text"] as? String { completion(.success(text)) }
                else { completion(.failure(GroqError.parse)) }
            }
        }
    }

    // MARK: Text aufräumen

    func cleanup(text: String, appName: String?, vocabulary: [String], apiKey: String, model: String,
                 completion: @escaping (Result<String, Error>) -> Void) {
        var req = URLRequest(url: base.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let payload: [String: Any] = [
            "model": model,
            "temperature": 0,
            "max_tokens": 2048,
            "messages": [
                ["role": "system", "content": CleanupPrompt.system(appName: appName, vocabulary: vocabulary)],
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
            guard (200..<300).contains(code), let j = json else {
                let apiMsg = (json?["error"] as? [String: Any])?["message"] as? String
                let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(.failure(GroqError.http(code, apiMsg ?? raw)))
                return
            }
            completion(.success(j))
        }.resume()
    }
}
