import Foundation

/// Output mode of a dictation. Switched with a modifier key during recording.
enum DictationMode: String, CaseIterable {
    case normal, prompt, translate
}

/// Decides from modifier and key events which mode is active.
///
/// Rules:
/// - Only a real tap counts: modifier pressed AND released again, without another key (`keyPressed()`)
///   or another modifier having been pressed in between. ⇧ + letter (capitalizing) or ⌥ + key (e.g. @ on a
///   German keyboard) therefore switches nothing. The switch happens on release.
///   This applies equally to hold mode and hands-free mode.
/// - ⇧ toggles Prompt on/off, the translate key (`translateModifier`) toggles Translate on/off;
///   the two are mutually exclusive (the one tapped last wins; released in the same event: Translate).
/// - While `recording == false` nothing is switched, but the key state is still tracked.
///   Hence a ⇧ already held BEFORE recording does not count (it was not pressed during recording).
/// - With the Control + ⌥ hotkey, ⌃ and ⌥ are part of the held talk key: only Prompt (⇧) exists there,
///   Translate is not available (`translateModifier` returns `[]`).
struct ModeTracker {
    let hotkey: Hotkey
    private(set) var mode: DictationMode = .normal
    /// Modifier state of the last event (also updated outside a recording).
    private var previous: Mods = []
    /// Mode keys pressed during recording that can still count as a tap.
    private var candidates: Mods = []

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
    }

    /// Call at every recording start. Resets the mode, not the tracked key state.
    mutating func reset() {
        mode = .normal
        candidates = []
    }

    /// Call on every keyDown (non-modifier): a ⇧/⌥ currently held is then not a tap.
    mutating func keyPressed() {
        candidates = []
    }

    /// Call on every flagsChanged event.
    /// - Returns: the new mode if it changed, otherwise nil.
    mutating func modifiersChanged(_ mods: Mods, recording: Bool) -> DictationMode? {
        let pressed = mods.subtracting(previous)
        let released = previous.subtracting(mods)
        previous = mods
        guard recording else {
            candidates = []
            return nil
        }
        let t = ModeTracker.translateModifier(for: hotkey)
        // Note: `contains([])` would always be true – hence exclude the empty set.
        let modeKeys: Mods = t.isEmpty ? .shift : Mods.shift.union(t)
        let old = mode
        if !released.isEmpty {
            let tapped = candidates.intersection(released)
            candidates.subtract(released)
            if tapped.contains(.shift) {
                mode = (mode == .prompt) ? .normal : .prompt
            }
            if !t.isEmpty && tapped.contains(t) {
                mode = (mode == .translate) ? .normal : .translate
            }
        }
        if !pressed.isEmpty {
            // Another modifier while a mode key is already held = combination, not a tap.
            if candidates.isEmpty {
                candidates = pressed.intersection(modeKeys)
            } else {
                candidates = []
            }
        }
        return mode == old ? nil : mode
    }

    /// Key for Translate: ⌥, or ⌃ if the talk key itself is ⌥; `[]` = not available (Control + ⌥).
    static func translateModifier(for hotkey: Hotkey) -> Mods {
        switch hotkey {
        case .fn, .rightCommand: return .option
        case .rightOption: return .control
        case .controlOption: return []
        }
    }
}
