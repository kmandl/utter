import Foundation

/// Protection for terminals: a line break in the pasted text would immediately execute a command there.
/// Therefore all line breaks become spaces in known terminal apps.
enum TerminalSafety {
    /// Bundle IDs of known terminal apps.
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

    /// In terminals: replace every line break (\r\n, \r, \n and other Unicode line separators) with a
    /// space and collapse runs of spaces into one. Otherwise unchanged.
    static func sanitize(_ text: String, bundleID: String?) -> String {
        guard isTerminal(bundleID) else { return text }
        var out = String.UnicodeScalarView()
        var lastWasSpace = false
        for scalar in text.unicodeScalars {
            // Line breaks and control characters (e.g. ESC, TAB) become spaces in the terminal.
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
