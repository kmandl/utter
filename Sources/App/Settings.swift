import Foundation
import Security

/// Settings (UserDefaults) + API key (keychain).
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
    /// Leave the dictated text on the clipboard after pasting (so it can be pasted again with ⌘V),
    /// instead of restoring what was there before. Off by default: your copied content is kept.
    var keepTextOnClipboard: Bool {
        get { d.object(forKey: "keepTextOnClipboard") as? Bool ?? false }
        set { d.set(newValue, forKey: "keepTextOnClipboard") }
    }
    var alwaysShowBar: Bool {
        get { d.object(forKey: "alwaysShowBar") as? Bool ?? true }
        set { d.set(newValue, forKey: "alwaysShowBar") }
    }
    /// "auto", "de" or "en"
    var language: String {
        get { d.string(forKey: "language") ?? "auto" }
        set { d.set(newValue, forKey: "language") }
    }
    /// Push-to-talk key (default fn)
    var hotkey: Hotkey {
        get { d.string(forKey: "hotkey").flatMap { Hotkey(rawValue: $0) } ?? .fn }
        set { d.set(newValue.rawValue, forKey: "hotkey") }
    }
    /// Target language of translate mode (default: English with a German UI, otherwise German).
    var translateTarget: TranslateTarget {
        get {
            d.string(forKey: "translateTarget").flatMap { TranslateTarget(rawValue: $0) }
                ?? TranslateTarget.defaultTarget(uiLang: L10n.lang)
        }
        set { d.set(newValue.rawValue, forKey: "translateTarget") }
    }
    /// The setup assistant was completed with "Done".
    var onboardingDone: Bool {
        get { d.bool(forKey: "onboardingDone") }
        set { d.set(newValue, forKey: "onboardingDone") }
    }
    var transcriptionModel: String { d.string(forKey: "sttModel") ?? "whisper-large-v3" }
    var cleanupModel: CleanupModel {
        get {
            let raw = d.string(forKey: "cleanupModel")
            if raw == "llama-3.1-8b-instant" { return .volume }   // carry over the old setting
            return raw.flatMap { CleanupModel(rawValue: $0) } ?? .quality
        }
        set { d.set(newValue.rawValue, forKey: "cleanupModel") }
    }

    // MARK: Dictionary

    var supportDir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Utter", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    var dictionaryURL: URL {
        let u = supportDir.appendingPathComponent("vocabulary.txt")
        if !FileManager.default.fileExists(atPath: u.path) {
            let t = L10n.t(.dictionaryHeader) + "\n"   // no pre-filled terms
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

    // MARK: API key in the keychain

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
        set { saveAPIKey(newValue) }
    }

    /// Saves the key (nil or empty = delete). Update first, only create one if none exists yet.
    /// - Returns: true if the keychain confirmed the operation.
    @discardableResult
    func saveAPIKey(_ value: String?) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        guard let v = value, !v.isEmpty, let data = v.data(using: .utf8) else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status != errSecSuccess {
            // Not present or not updatable (e.g. an old entry from a differently signed version):
            // delete and recreate so that the entry belongs to the current app.
            if status != errSecItemNotFound { SecItemDelete(base as CFDictionary) }
            var add = base
            add[kSecValueData as String] = data
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess
    }
}
