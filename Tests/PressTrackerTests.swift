import Foundation

func pressTrackerTests() {
    run("PressTracker") {
        // holdThenRelease
        do {
            let p = PressTracker()
            check(p.press(at: 0) == .start(handsFree: false), "holdStart")
            check(p.isRecording && !p.isHandsFree, "holdState")
            check(p.revealDue(at: 0.2) == .reveal, "holdReveal")
            check(p.revealDue(at: 0.3) == .none, "holdRevealOnce")
            check(p.release(at: 1.0) == .finish, "holdFinish")
            check(!p.isRecording, "holdIdleAfter")
        }
        // shortTapCancelsSilently
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            check(p.release(at: 0.1) == .cancel(audible: false), "shortTapCancel")
            check(!p.isRecording, "shortTapIdle")
        }
        // doubleTapHandsFree
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            _ = p.release(at: 0.1)
            check(p.press(at: 0.3) == .start(handsFree: true), "doubleTapStart")
            check(p.isHandsFree, "doubleTapState")
            check(p.revealDue(at: 0.5) == .none, "doubleTapAlreadyRevealed")
        }
        // doubleTapTooSlow
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            _ = p.release(at: 0.1)
            check(p.press(at: 0.6) == .start(handsFree: false), "tooSlowStart")
            check(!p.isHandsFree, "tooSlowState")
        }
        // handsFreeTapFinishes
        do {
            let p = PressTracker()
            _ = p.press(at: 0); _ = p.release(at: 0.1); _ = p.press(at: 0.3)
            check(p.release(at: 0.35) == .none, "handsFreeReleaseIgnored")
            check(p.press(at: 2.0) == .finish, "handsFreeTapFinish")
            check(!p.isRecording, "handsFreeIdleAfter")
            check(p.release(at: 2.1) == .none, "handsFreeLateRelease")
        }
        // escCancelsHandsFree
        do {
            let p = PressTracker()
            _ = p.click()
            check(p.otherKey(36, keyHeld: false) == .none, "escOtherIgnored")
            check(p.otherKey(53, keyHeld: false) == .cancel(audible: true), "escCancel")
            check(!p.isRecording, "escIdle")
            check(p.otherKey(53, keyHeld: false) == .none, "escWhenIdle")
        }
        // otherKeyWhileHolding
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            check(p.otherKey(53, keyHeld: false) == .none, "otherNotHeld")
            check(p.otherKey(122, keyHeld: true) == .cancel(audible: false), "otherHeldCancel")
            check(!p.isRecording, "otherIdle")
            check(p.release(at: 0.5) == .none, "otherLateRelease")
        }
        // strayKeyAfterRevealIgnored: after the bar is shown, another key no longer cancels.
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            check(p.revealDue(at: 0.2) == .reveal, "strayRevealed")
            check(p.otherKey(48, keyHeld: true) == .none, "strayTabIgnored")       // e.g. ⌘-Tab
            check(p.otherKey(124, keyHeld: true) == .none, "strayArrowIgnored")
            check(p.isRecording && !p.isHandsFree, "strayStillRecording")
            check(p.release(at: 5.0) == .finish, "strayFinishOnRelease")
            check(!p.isRecording, "strayIdleAfter")
        }
        // escAfterRevealCancelsHold: Esc also cancels a held dictation after the bar is shown (with sound).
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            _ = p.revealDue(at: 0.2)
            check(p.otherKey(53, keyHeld: true) == .cancel(audible: true), "holdEscCancel")
            check(!p.isRecording, "holdEscIdle")
            check(p.release(at: 1.0) == .none, "holdEscLateRelease")
        }
        // clickToggles
        do {
            let p = PressTracker()
            check(p.click() == .start(handsFree: true), "clickStart")
            check(p.isHandsFree, "clickState")
            check(p.click() == .finish, "clickFinish")
            check(!p.isRecording, "clickIdle")
        }
        // noStartWhileProcessing
        do {
            let p = PressTracker()
            p.processingStarted()
            check(p.press(at: 0) == .none, "processingPress")
            check(p.click() == .none, "processingClick")
            check(!p.isRecording, "processingIdle")
            p.processingEnded()
            check(p.press(at: 1) == .start(handsFree: false), "afterProcessing")
        }
        // resetClearsState
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            check(p.isRecording, "resetPrecondition")
            p.reset()
            check(!p.isRecording && !p.isHandsFree, "resetClears")
            check(p.release(at: 0.1) == .none, "resetRelease")
        }
    }
}
