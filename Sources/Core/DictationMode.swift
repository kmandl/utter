import Foundation

/// Ausgabe-Modus eines Diktats. Wird während der Aufnahme per Zusatztaste umgeschaltet.
enum DictationMode: String, CaseIterable {
    case normal, prompt, translate
}

/// Entscheidet aus den Modifier-Ereignissen, welcher Modus aktiv ist.
///
/// Regeln:
/// - Nur der Übergang „Taste gedrückt“ zählt (vorheriger Zustand wird gemerkt); Halten schaltet nicht erneut.
/// - ⇧ schaltet Prompt an/aus, die Übersetzen-Taste (`translateModifier`) schaltet Übersetzen an/aus;
///   beide schließen sich aus (das zuletzt gedrückte gewinnt; kommen beide im selben Ereignis, gewinnt Übersetzen).
/// - Während `recording == false` wird nichts umgeschaltet, der Tastenzustand aber weiter gemerkt.
///   Darum zählt ein schon VOR der Aufnahme gehaltenes ⇧ nicht als neuer Druck.
/// - Beim Hotkey Control + ⌥ sind ⌃ und ⌥ Teil der gehaltenen Sprechtaste: dort gibt es nur Prompt (⇧),
///   Übersetzen ist nicht verfügbar (`translateModifier` liefert `[]`).
struct ModeTracker {
    let hotkey: Hotkey
    private(set) var mode: DictationMode = .normal
    /// Modifier-Zustand des letzten Ereignisses (auch außerhalb einer Aufnahme aktualisiert).
    private var previous: Mods = []

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
    }

    /// Bei jedem Aufnahmestart aufrufen. Setzt nur den Modus zurück, nicht den gemerkten Tastenzustand.
    mutating func reset() {
        mode = .normal
    }

    /// Bei jedem flagsChanged-Ereignis aufrufen.
    /// - Returns: den neuen Modus, wenn er sich geändert hat, sonst nil.
    mutating func modifiersChanged(_ mods: Mods, recording: Bool) -> DictationMode? {
        let pressed = mods.subtracting(previous)
        previous = mods
        guard recording else { return nil }
        let old = mode
        if pressed.contains(.shift) {
            mode = (mode == .prompt) ? .normal : .prompt
        }
        let t = ModeTracker.translateModifier(for: hotkey)
        // Achtung: `contains([])` wäre immer true – darum leere Menge ausschließen.
        if !t.isEmpty && pressed.contains(t) {
            mode = (mode == .translate) ? .normal : .translate
        }
        return mode == old ? nil : mode
    }

    /// Taste für Übersetzen: ⌥, bzw. ⌃ wenn die Sprechtaste selbst ⌥ ist; `[]` = nicht verfügbar (Control + ⌥).
    static func translateModifier(for hotkey: Hotkey) -> Mods {
        switch hotkey {
        case .fn, .rightCommand: return .option
        case .rightOption: return .control
        case .controlOption: return []
        }
    }
}
