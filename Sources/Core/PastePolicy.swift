import Foundation

/// Rules for saving and restoring the clipboard around a paste (`Paster`).
enum ClipboardPolicy {
    /// Larger clipboards are not copied (reading all the data would hang). Instead `Paster` then pastes
    /// the text via accessibility; only if that fails is the clipboard replaced.
    static let maxSnapshotBytes = 10 * 1024 * 1024
    /// Wait after ⌘V before the old clipboard comes back (slow apps read late).
    static let defaultRestoreDelay: TimeInterval = 2.0
    /// Never restore content with `org.nspasteboard.ConcealedType` (e.g. a password from a password manager)
    /// early – otherwise a slow app might paste it instead of the dictation.
    static let minConcealedRestoreDelay: TimeInterval = 2.0

    static func restoreDelay(concealed: Bool) -> TimeInterval {
        concealed ? max(defaultRestoreDelay, minConcealedRestoreDelay) : defaultRestoreDelay
    }

    /// The dictation is put on the clipboard "on demand": macOS asks Utter for the text when an app
    /// actually pastes. Shortly after that read, the previous clipboard comes back – instead of always
    /// waiting `defaultRestoreDelay`, which is only the upper limit if nobody reads it.
    static let restoreDelayAfterRead: TimeInterval = 0.4

    /// When to restore: `restoreDelayAfterRead` after the (last) read, but never later than the fallback.
    /// A concealed original (e.g. a password) never comes back early: any reader – also a clipboard
    /// manager – could trigger the read before the target app has pasted.
    static func restoreTime(writtenAt: Date, lastReadAt: Date?, fallback: TimeInterval = defaultRestoreDelay,
                            concealed: Bool = false) -> Date {
        let latest = writtenAt.addingTimeInterval(fallback)
        guard !concealed, let read = lastReadAt else { return latest }
        return min(read.addingTimeInterval(restoreDelayAfterRead), latest)
    }

    /// Where the clipboard backup for a paste comes from.
    enum SnapshotSource: Equatable {
        /// The clipboard still holds Utter's own last dictation (pastes in quick succession):
        /// keep using the already waiting backup of the original content, do not back up the dictation.
        case reusePending
        /// Back up anew (someone else has changed the clipboard since, or nothing is waiting).
        case takeNew
    }

    /// `ownChangeCount`: `changeCount` after Utter's last write, while the restore is pending.
    static func snapshotSource(currentChangeCount: Int, ownChangeCount: Int?) -> SnapshotSource {
        guard let own = ownChangeCount, own == currentChangeCount else { return .takeNew }
        return .reusePending
    }
}

/// Which key is ⌘V: the key that produces "v" in the current keyboard layout (Dvorak, Colemak,
/// AZERTY …), not always the physical V key of the US keyboard.
enum PasteKey {
    /// `kVK_ANSI_V` (Carbon) – fallback if the layout is not readable.
    static let ansiV: UInt16 = 9
    /// Highest normal virtual key code.
    static let maxKeyCode: UInt16 = 127

    /// `translate(code)`: character of this key (with ⌘, without ⇧) in the current layout, nil = none.
    /// The ANSI V key wins if it produces "v"; otherwise the first matching key; otherwise ANSI V.
    static func keyCode(producing character: String = "v", translate: (UInt16) -> String?) -> UInt16 {
        let wanted = character.lowercased()
        if translate(ansiV)?.lowercased() == wanted { return ansiV }
        for code in 0...maxKeyCode where translate(code)?.lowercased() == wanted {
            return code
        }
        return ansiV
    }
}
