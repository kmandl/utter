import Foundation

/// Modifier-Zustand eines Tastenereignisses (Foundation-only Abbild von NSEvent.ModifierFlags).
struct Mods: OptionSet {
    let rawValue: Int
    static let control = Mods(rawValue: 1 << 0)
    static let option = Mods(rawValue: 1 << 1)
    static let command = Mods(rawValue: 1 << 2)
    static let function = Mods(rawValue: 1 << 3)
    /// Seitenspezifisch: nur gesetzt, solange die RECHTE Taste unten ist (die aggregierten
    /// Flags bleiben auch bei gehaltener linker Taste gesetzt).
    static let rightOption = Mods(rawValue: 1 << 4)
    static let rightCommand = Mods(rawValue: 1 << 5)
    /// ⇧ (links oder rechts); schaltet während der Aufnahme den Prompt-Modus.
    static let shift = Mods(rawValue: 1 << 6)
}

/// Wählbare Push-to-talk-Taste.
enum Hotkey: String, CaseIterable {
    case fn, rightOption, rightCommand, controlOption

    /// `true` = Taste unten, `false` = Taste oben, `nil` = Ereignis betrifft diese Taste nicht.
    /// Gedacht für flagsChanged-Ereignisse.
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
