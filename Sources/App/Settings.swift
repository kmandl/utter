import Foundation
import Security

/// Einstellungen (UserDefaults) + API-Key (Schlüsselbund).
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    var cleanupEnabled: Bool {
        get { d.object(forKey: "cleanup") as? Bool ?? true }
        set { d.set(newValue, forKey: "cleanup") }
    }
    var soundsEnabled: Bool {
        get { d.object(forKey: "sounds") as? Bool ?? false }
        set { d.set(newValue, forKey: "sounds") }
    }
    var alwaysShowBar: Bool {
        get { d.object(forKey: "alwaysShowBar") as? Bool ?? true }
        set { d.set(newValue, forKey: "alwaysShowBar") }
    }
    /// "auto", "de" oder "en"
    var language: String {
        get { d.string(forKey: "language") ?? "auto" }
        set { d.set(newValue, forKey: "language") }
    }
    /// Push-to-talk-Taste (Standard fn)
    var hotkey: Hotkey {
        get { d.string(forKey: "hotkey").flatMap { Hotkey(rawValue: $0) } ?? .fn }
        set { d.set(newValue.rawValue, forKey: "hotkey") }
    }
    /// Einrichtungs-Assistent wurde mit „Fertig“ abgeschlossen.
    var onboardingDone: Bool {
        get { d.bool(forKey: "onboardingDone") }
        set { d.set(newValue, forKey: "onboardingDone") }
    }
    var transcriptionModel: String { d.string(forKey: "sttModel") ?? "whisper-large-v3" }
    var cleanupModel: CleanupModel {
        get { d.string(forKey: "cleanupModel").flatMap { CleanupModel(rawValue: $0) } ?? .quality }
        set { d.set(newValue.rawValue, forKey: "cleanupModel") }
    }

    // MARK: Wörterbuch

    var supportDir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Utter", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    var dictionaryURL: URL {
        let u = supportDir.appendingPathComponent("vocabulary.txt")
        if !FileManager.default.fileExists(atPath: u.path) {
            let t = L10n.t(.dictionaryHeader) + "\nClaude\nClaude Code\nSupabase\n"
            try? t.write(to: u, atomically: true, encoding: .utf8)
        }
        return u
    }

    var vocabulary: [String] {
        guard let s = try? String(contentsOf: dictionaryURL, encoding: .utf8) else { return [] }
        return s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    // MARK: API-Key im Schlüsselbund

    private let service = "com.kmandl.utter"
    private let account = "groq-api-key"

    var apiKey: String? {
        get {
            let q: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data,
                  let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
            return s
        }
        set {
            let base: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            SecItemDelete(base as CFDictionary)
            guard let v = newValue, !v.isEmpty, let data = v.data(using: .utf8) else { return }
            var add = base
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
