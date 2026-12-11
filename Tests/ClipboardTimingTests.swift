import Foundation

/// When the previous clipboard comes back after a paste.
func clipboardTimingTests() {
    run("ClipboardTiming") {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }
        func same(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 0.000_001 }
        check(same(ClipboardPolicy.restoreTime(writtenAt: t0, lastReadAt: nil), at(2.0)),
              "noReadFallsBackToTwoSeconds")
        check(same(ClipboardPolicy.restoreTime(writtenAt: t0, lastReadAt: at(0.05)), at(0.45)),
              "restoreShortlyAfterRead")
        check(same(ClipboardPolicy.restoreTime(writtenAt: t0, lastReadAt: at(1.9)), at(2.0)),
              "neverLaterThanFallback")
        check(same(ClipboardPolicy.restoreTime(writtenAt: t0, lastReadAt: nil, fallback: 3), at(3)),
              "customFallback")
        check(same(ClipboardPolicy.restoreTime(writtenAt: t0, lastReadAt: at(0.05), concealed: true), at(2.0)),
              "concealedNeverEarly")
        check(ClipboardPolicy.restoreDelayAfterRead < ClipboardPolicy.defaultRestoreDelay, "afterReadIsShorter")
    }
}
