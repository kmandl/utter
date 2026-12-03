import Foundation

/// Schutz für Terminals: Ein Zeilenumbruch im eingefügten Text würde dort sofort einen Befehl ausführen.
/// Deshalb werden in bekannten Terminal-Apps alle Zeilenumbrüche zu Leerzeichen.
enum TerminalSafety {
    /// Bundle-IDs bekannter Terminal-Apps.
    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "io.alacritty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
    ]

    static func isTerminal(_ bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return terminalBundleIDs.contains(id)
    }

    /// In Terminals: jeden Zeilenumbruch (\r\n, \r, \n und andere Unicode-Zeilentrenner) durch ein
    /// Leerzeichen ersetzen und Folgen von Leerzeichen zu einem zusammenfassen. Sonst unverändert.
    static func sanitize(_ text: String, bundleID: String?) -> String {
        guard isTerminal(bundleID) else { return text }
        var out = String.UnicodeScalarView()
        var lastWasSpace = false
        for scalar in text.unicodeScalars {
            // Zeilenumbrüche und Steuerzeichen (z. B. ESC, TAB) werden im Terminal zu Leerzeichen.
            let isSpace = scalar == " " || CharacterSet.newlines.contains(scalar)
                || CharacterSet.controlCharacters.contains(scalar)
            if isSpace {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else {
                out.append(scalar)
                lastWasSpace = false
            }
        }
        return String(out)
    }
}
