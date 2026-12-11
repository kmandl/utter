import Foundation

/// Modifier state of a key event (Foundation-only mirror of NSEvent.ModifierFlags).
struct Mods: OptionSet {
    let rawValue: Int
    static let control = Mods(rawValue: 1 << 0)
    static let option = Mods(rawValue: 1 << 1)
    static let command = Mods(rawValue: 1 << 2)
    static let function = Mods(rawValue: 1 << 3)
    /// Side-specific: set only while the RIGHT key is down (the aggregated flags
    /// stay set even while the left key is held).
    static let rightOption = Mods(rawValue: 1 << 4)
    static let rightCommand = Mods(rawValue: 1 << 5)
    /// ⇧ (left or right); toggles Prompt mode during recording.
    static let shift = Mods(rawValue: 1 << 6)
}

/// Selectable push-to-talk key.
enum Hotkey: String, CaseIterable {
    case fn, rightOption, rightCommand, controlOption

    /// `true` = key down, `false` = key up, `nil` = event does not concern this key.
    /// Intended for flagsChanged events.
    func isDown(keyCode: UInt16, mods: Mods) -> Bool? {
        switch self {
        case .fn:
            return keyCode == 63 ? mods.contains(.function) : nil
        case .rightOption:
            return keyCode == 61 ? mods.contains(.rightOption) : nil
        case .rightCommand:
            return keyCode == 54 ? mods.contains(.rightCommand) : nil
        case .controlOption:
            return mods.contains(.control) && mods.contains(.option)
        }
    }
}
