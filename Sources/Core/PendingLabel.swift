import Foundation

/// Menu label of a saved recording, e.g. "Today 14:32 · 12 s" or
/// "Yesterday 09:10 · 4 s · Prompt". Utter does not know the content before sending – recordings
/// can only be told apart by time, length and mode.
enum PendingLabel {
    /// At most this many recordings are listed individually in the menu (newest first); the rest via "Send all".
    static let maxListed = 20

    static func text(date: Date, duration: TimeInterval?, mode: DictationMode, now: Date,
                     calendar: Calendar = .current, lang: Lang = L10n.lang) -> String {
        var parts = [day(date, now: now, calendar: calendar, lang: lang) + " " + time(date, calendar: calendar)]
        if let d = duration { parts.append(length(d)) }
        switch mode {
        case .normal: break
        case .prompt: parts.append(L10n.text(.modePrompt, lang))
        case .translate: parts.append(L10n.text(.labelTranslate, lang))
        }
        return parts.joined(separator: " · ")
    }

    /// "Today", "Yesterday" or the date (de "4.12.", en "12/4").
    static func day(_ date: Date, now: Date, calendar: Calendar, lang: Lang) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return L10n.text(.labelToday, lang) }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) {
            return L10n.text(.labelYesterday, lang)
        }
        let c = calendar.dateComponents([.day, .month], from: date)
        let d = c.day ?? 0, m = c.month ?? 0
        switch lang {
        case .de: return "\(d).\(m)."
        case .en: return "\(m)/\(d)"
        }
    }

    static func time(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02ld:%02ld", c.hour ?? 0, c.minute ?? 0)
    }

    /// "12 s" (at least 1 s) or, from one minute on, "1:05 min".
    static func length(_ seconds: TimeInterval) -> String {
        let s = max(1, Int(seconds.rounded()))
        if s < 60 { return "\(s) s" }
        return String(format: "%ld:%02ld min", s / 60, s % 60)
    }
}
