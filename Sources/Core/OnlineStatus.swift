import Foundation

/// What a report from `NetworkWatcher` means for the display.
enum ConnectivityEvent: Equatable {
    /// First report after startup (no "back online").
    case initial(online: Bool)
    case wentOffline
    /// Back online after `offlineFor` seconds without a connection.
    case backOnline(offlineFor: TimeInterval)
    /// Same state as before.
    case unchanged
}

/// Remembers the last connection state (and since when offline) and classifies new reports.
/// `now`: monotonic time in seconds (e.g. `ProcessInfo.systemUptime`).
struct ConnectivityTracker {
    /// nil = no report yet.
    private(set) var online: Bool?
    /// Time since which offline (nil = online or no report yet).
    private(set) var offlineSince: TimeInterval?

    mutating func update(_ isOnline: Bool, now: TimeInterval) -> ConnectivityEvent {
        let before = online
        online = isOnline
        guard let b = before else {
            offlineSince = isOnline ? nil : now
            return .initial(online: isOnline)
        }
        if b == isOnline { return .unchanged }
        if !isOnline {
            offlineSince = now
            return .wentOffline
        }
        let since = offlineSince ?? now
        offlineSince = nil
        return .backOnline(offlineFor: max(0, now - since))
    }
}

/// Texts of the online/offline indicator in the bar.
enum OnlineStatus {
    /// Separator between mode and "Offline" during recording.
    static let separator = " · "
    /// "Offline" must have been shown at least this long (seconds) – a brief flicker shows nothing.
    static let minOfflineForNotice: TimeInterval = 2
    /// Without saved recordings, report only after an interruption this long (seconds) (Wi-Fi hiccups).
    static let minOfflineWithoutPending: TimeInterval = 10
    /// Never report within this long after waking (seconds): Wi-Fi reconnects then anyway.
    static let wakeQuietPeriod: TimeInterval = 10

    /// Show "back online"? Only if "Offline" was visible for at least 2 s AND (recordings are saved
    /// OR the interruption lasted at least 10 s), and not within the first 10 s after waking.
    /// `sinceWake`: seconds since the last wake from sleep (nil = none since startup).
    static func announcesBackOnline(offlineFor: TimeInterval, pendingCount: Int,
                                    sinceWake: TimeInterval?) -> Bool {
        if let w = sinceWake, w < wakeQuietPeriod { return false }
        guard offlineFor >= minOfflineForNotice else { return false }
        return pendingCount > 0 || offlineFor >= minOfflineWithoutPending
    }

    /// Permanent text of the small bar when idle; nil = online (no text).
    static func idleLabel(online: Bool, lang: Lang = L10n.lang) -> String? {
        online ? nil : L10n.text(.statusOffline, lang)
    }

    /// Text next to the waveform: mode (if active) and, when offline, "Offline", e.g. "Prompt · Offline".
    static func recordingLabel(mode: String?, online: Bool, lang: Lang = L10n.lang) -> String? {
        if online { return mode }
        let offline = L10n.text(.statusOffline, lang)
        guard let m = mode, !m.isEmpty else { return offline }
        return m + separator + offline
    }

    /// Message when the connection is back; with the count if recordings are saved.
    static func backOnlineMessage(pendingCount: Int, lang: Lang = L10n.lang) -> String {
        guard pendingCount > 0 else { return L10n.text(.msgBackOnline, lang) }
        return L10n.text(.msgBackOnlinePending, lang).replacingOccurrences(of: "%@", with: String(pendingCount))
    }
}
