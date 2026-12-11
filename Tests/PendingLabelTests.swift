import Foundation

/// Label of saved recordings in the menu (day, time, length, mode).
func pendingLabelTests() {
    run("PendingLabel") {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
            cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }
        let now = at(2026, 12, 8, 15, 0)

        check(PendingLabel.text(date: at(2026, 12, 8, 14, 32), duration: 12, mode: .normal, now: now,
                                calendar: cal, lang: .de) == "Heute 14:32 · 12 s", "todayGerman")
        check(PendingLabel.text(date: at(2026, 12, 7, 9, 5), duration: 4.4, mode: .prompt, now: now,
                                calendar: cal, lang: .de) == "Gestern 09:05 · 4 s · Prompt", "yesterdayPrompt")
        check(PendingLabel.text(date: at(2026, 12, 6, 23, 59), duration: 65, mode: .translate, now: now,
                                calendar: cal, lang: .de) == "6.12. 23:59 · 1:05 min · Übersetzen", "olderTranslate")
        check(PendingLabel.text(date: at(2026, 12, 6, 8, 0), duration: nil, mode: .normal, now: now,
                                calendar: cal, lang: .en) == "12/6 08:00", "englishNoDuration")
        check(PendingLabel.text(date: at(2026, 12, 8, 0, 1), duration: 0.2, mode: .normal, now: now,
                                calendar: cal, lang: .en) == "Today 00:01 · 1 s", "todayEnglishMinOneSecond")
        check(PendingLabel.length(59.6) == "1:00 min", "roundsToMinute")
        check(PendingLabel.length(600) == "10:00 min", "tenMinutes")
        // Month change: the 1st of the month, "Yesterday" is the last day of the previous month.
        let firstOfMonth = at(2027, 1, 1, 10, 0)
        check(PendingLabel.day(at(2026, 12, 31, 22, 0), now: firstOfMonth, calendar: cal, lang: .de) == "Gestern",
              "yesterdayAcrossYear")
        check(PendingLabel.maxListed == 20, "maxListed")
    }
}
