import Foundation

/// Error of a transcription, modeled independently of AppKit/URLSession (testable).
enum TranscriptionFailure: Equatable {
    /// Groq answered with this HTTP status; `message`: error text from the API (never log it).
    case http(status: Int, message: String)
    /// 2xx, but unexpected response (e.g. Wi-Fi login page instead of Groq).
    case parse
    /// Network error from `NSURLErrorDomain` (offline, timeout, DNS, TLS …).
    case url(code: Int)
    /// The recording itself is locally unreadable or empty – will never become readable.
    case unreadableFile
    /// Any other, unknown error.
    case other
}

/// What happens to the file after an error when sending saved recordings.
enum FailureAction: Equatable {
    /// Keep the file and stop: the error would hit every further file the same way (key, account, network, limit …).
    case keepAndStop
    /// Keep the file, continue with the next one (affects only this file or this request).
    case keepAndSkip
    /// Delete the file: it is itself unusable (unreadable or empty).
    case discardFile
}

/// Basic rule: a recording is deleted only if its text was delivered, it is itself unusable
/// or you delete it. Any other error preserves it (see `PendingFiles`).
enum RetryPolicy {
    /// Raw value of `URLError.cancelled` (NSURLErrorCancelled).
    static let cancelledURLErrorCode = -999
    /// Raw value of `URLError.timedOut` (NSURLErrorTimedOut).
    static let timedOutURLErrorCode = -1001

    /// Live dictation: keep the recording for later? Always – unless the file itself is unusable.
    /// (Also 400/403/404/407, 413, a retired model, `.parse` and any network error.)
    static func keepsLiveRecording(_ f: TranscriptionFailure) -> Bool {
        if case .unreadableFile = f { return false }
        return true
    }

    /// Sending saved recordings: what to do with this file and the rest?
    /// - Unreadable/empty file → delete, continue.
    /// - Timeout (URL -1001, HTTP 408), 413 (too large), 400/422 about the file, `.parse` → keep, continue.
    /// - Anything else (401, 403, 404, 407, 400 unrelated to the file, 429, 3xx, 5xx, network error,
    ///   unknown) → keep all the rest and stop.
    static func batchAction(_ f: TranscriptionFailure) -> FailureAction {
        switch f {
        case .unreadableFile:
            return .discardFile
        case .parse:
            return .keepAndSkip
        case .url(let code):
            return code == timedOutURLErrorCode ? .keepAndSkip : .keepAndStop
        case .http(let status, let message):
            switch status {
            case 408, 413: return .keepAndSkip
            case 400, 422: return isAboutFile(message) ? .keepAndSkip : .keepAndStop
            default: return .keepAndStop
            }
        case .other:
            return .keepAndStop
        }
    }

    /// Does an API error text refer to the audio file (e.g. "could not process file")?
    /// A retired model or an invalid language, by contrast, affects every file.
    static func isAboutFile(_ message: String) -> Bool {
        let m = message.lowercased()
        return ["file", "audio", "media"].contains { m.contains($0) }
    }
}

/// Overlay messages about saved recordings (at most 40 characters).
enum FailureMessages {
    /// Genuine "no internet" errors: `notConnectedToInternet` (-1009), `networkConnectionLost` (-1005).
    /// Anything else (TLS, proxy, DNS, no connection to the server, timeout …) means: the Mac is
    /// connected, but does not reach Groq.
    static let offlineURLErrorCodes: Set<Int> = [-1009, -1005]

    static func isOffline(urlErrorCode code: Int) -> Bool {
        offlineURLErrorCodes.contains(code)
    }

    /// Message when a recording was saved after this error.
    static func saved(_ f: TranscriptionFailure, lang: Lang = L10n.lang) -> String {
        switch f {
        case .http(let status, _):
            switch status {
            case 401: return L10n.text(.msgSavedInvalidKey, lang)
            case 413: return L10n.text(.msgSavedTooLong, lang)
            case 300...399: return L10n.text(.msgSavedUnreachable, lang)   // redirect ≈ Wi-Fi login page
            case 408, 429, 500...599: return L10n.text(.msgSavedBusy, lang)
            default:
                return L10n.text(.msgSavedGroqError, lang).replacingOccurrences(of: "%@", with: String(status))
            }
        case .url(let code):
            return L10n.text(isOffline(urlErrorCode: code) ? .msgSavedOffline : .msgSavedUnreachable, lang)
        case .parse:
            // 2xx, but no Groq response (e.g. Wi-Fi login page): connected, but Groq not reached.
            return L10n.text(.msgSavedUnreachable, lang)
        case .unreadableFile, .other:
            return L10n.text(.msgSavedFailed, lang)
        }
    }
}
