import Foundation

/// Entscheidet, ob eine fehlgeschlagene Transkription später erneut gesendet werden kann.
/// Dann wird die Aufnahme aufbewahrt (siehe `PendingFiles`) statt gelöscht.
enum RetryPolicy {
    /// Rohwert von `URLError.cancelled` (NSURLErrorCancelled).
    static let cancelledURLErrorCode = -999

    /// HTTP-Status der Groq-API: 401 (Key ungültig – nach Korrektur erneut senden), 408, 429 und 5xx
    /// lohnen einen neuen Versuch, ebenso 3xx (Umleitung, z. B. WLAN-Anmeldeseite im Hotel).
    /// 400, 413 und alles andere nicht.
    static func isRetryable(httpStatus: Int) -> Bool {
        switch httpStatus {
        case 300...399: return true
        case 401, 408, 429: return true
        case 500...599: return true
        default: return false
        }
    }

    /// Beim Senden gespeicherter Aufnahmen: Lohnt es sich nach diesem (vorübergehenden) HTTP-Fehler,
    /// die übrigen Aufnahmen gar nicht erst zu versuchen? Nur bei 401 (Key ungültig) und 429 (Limit),
    /// die jede weitere Anfrage genauso treffen. Bei 408, 3xx und 5xx wird die Datei übersprungen.
    static func stopsBatch(httpStatus: Int) -> Bool {
        httpStatus == 401 || httpStatus == 429
    }

    /// Fehler aus `NSURLErrorDomain` (offline, Zeitüberschreitung, DNS …): alle außer „abgebrochen“.
    static func isRetryable(urlErrorCode: Int) -> Bool {
        urlErrorCode != cancelledURLErrorCode
    }
}
