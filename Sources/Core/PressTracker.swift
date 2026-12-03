import Foundation

/// Ergebnis eines Tastenereignisses; die App übersetzt es in Recorder-/Overlay-/Sound-Aufrufe.
enum PressAction: Equatable {
    case none
    /// Aufnahme starten. Bei `handsFree: true` zeigt die App die Leiste sofort (keine Wartezeit).
    case start(handsFree: Bool)
    /// Leiste/Ton für die laufende Aufnahme zeigen (nach `tapThreshold`).
    case reveal
    case finish
    /// Aufnahme verwerfen; `audible`: Abbruch-Ton erlaubt (die App spielt ihn nur, wenn die Leiste sichtbar war).
    case cancel(audible: Bool)
}

/// Reiner Zustandsautomat für fn halten / 2× tippen / Klick. Kennt weder Zeitgeber noch UI.
/// Die App plant nach `tapThreshold` selbst `revealDue(at:)` und bricht den Zeitgeber bei jedem
/// anderen Ereignis ab.
final class PressTracker {
    private enum Mode { case idle, holding, handsFree }

    let tapThreshold: TimeInterval
    let doubleTapWindow: TimeInterval

    private var mode: Mode = .idle
    private var revealed = false
    private var processing = false
    private var lastTapRelease: TimeInterval?

    init(tapThreshold: TimeInterval = 0.2, doubleTapWindow: TimeInterval = 0.4) {
        self.tapThreshold = tapThreshold
        self.doubleTapWindow = doubleTapWindow
    }

    var isRecording: Bool { mode != .idle }
    var isHandsFree: Bool { mode == .handsFree }
    var isProcessing: Bool { processing }

    func press(at t: TimeInterval) -> PressAction {
        if processing { return .none }
        switch mode {
        case .idle:
            var doubleTap = false
            if let last = lastTapRelease { doubleTap = (t - last) < doubleTapWindow }
            lastTapRelease = nil
            mode = doubleTap ? .handsFree : .holding
            revealed = doubleTap   // freihändig wird sofort gezeigt
            return .start(handsFree: doubleTap)
        case .handsFree:
            return endRecording()
        case .holding:
            return .none
        }
    }

    func release(at t: TimeInterval) -> PressAction {
        guard mode == .holding else { return .none }
        if revealed { return endRecording() }
        mode = .idle
        lastTapRelease = t
        return .cancel(audible: false)
    }

    func revealDue(at t: TimeInterval) -> PressAction {
        guard mode != .idle, !revealed else { return .none }
        revealed = true
        return .reveal
    }

    func otherKey(_ keyCode: UInt16, keyHeld: Bool) -> PressAction {
        switch mode {
        case .holding:
            // Taste + andere Taste = normales Tastenkürzel → nicht diktieren
            guard keyHeld else { return .none }
            return cancelRecording(audible: false)
        case .handsFree:
            return keyCode == 53 ? cancelRecording(audible: true) : .none   // Esc
        case .idle:
            return .none
        }
    }

    func click() -> PressAction {
        if processing { return .none }
        switch mode {
        case .idle:
            lastTapRelease = nil
            mode = .handsFree
            revealed = true
            return .start(handsFree: true)
        case .handsFree:
            return endRecording()
        case .holding:
            return .none
        }
    }

    /// Höchstdauer einer Aufnahme (gehalten oder freihändig); danach beendet die App sie normal.
    static let maxRecordingDuration: TimeInterval = 600

    /// Die App meldet, dass `maxRecordingDuration` abgelaufen ist: laufende Aufnahme normal beenden.
    func timeLimitReached() -> PressAction {
        guard mode != .idle, !processing else { return .none }
        return endRecording()
    }

    func processingStarted() { processing = true }
    func processingEnded() { processing = false }

    func reset() {
        mode = .idle
        revealed = false
        processing = false
        lastTapRelease = nil
    }

    private func endRecording() -> PressAction {
        mode = .idle
        revealed = false
        return .finish
    }

    private func cancelRecording(audible: Bool) -> PressAction {
        mode = .idle
        revealed = false
        return .cancel(audible: audible)
    }
}
