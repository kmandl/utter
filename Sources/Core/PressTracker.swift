import Foundation

/// Result of a key event; the app translates it into Recorder/overlay/sound calls.
enum PressAction: Equatable {
    case none
    /// Start recording. With `handsFree: true` the app shows the bar immediately (no delay).
    case start(handsFree: Bool)
    /// Show the bar/sound for the running recording (after `tapThreshold`).
    case reveal
    case finish
    /// Discard the recording; `audible`: cancel sound allowed (the app plays it only if the bar was visible).
    case cancel(audible: Bool)
}

/// Pure state machine for fn hold / double tap / click. Knows neither timers nor UI.
/// After `tapThreshold` the app schedules `revealDue(at:)` itself and cancels the timer on every
/// other event.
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
            revealed = doubleTap   // hands-free is shown immediately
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
            guard keyHeld else { return .none }
            // Before the bar is shown (< tapThreshold): key + another key = keyboard shortcut → do not dictate.
            if !revealed { return cancelRecording(audible: false) }
            // After that a real dictation is running: ignore accidental keys, only Esc cancels (with sound).
            return keyCode == 53 ? cancelRecording(audible: true) : .none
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

    /// Maximum duration of a recording (held or hands-free); after that the app ends it normally.
    static let maxRecordingDuration: TimeInterval = 600

    /// The app reports that `maxRecordingDuration` has elapsed: end the running recording normally.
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
