import AppKit
import ApplicationServices

/// Swallows Esc (keyDown, key code 53) while a recording is running, so that Esc cancels only Utter and
/// does not additionally reach the front app (closing a dialog, leaving vim insert mode ...).
///
/// A minimal `CGEventTap` for keyDown only, which is off outside a recording (no event
/// is then touched). Needs Accessibility access. If it cannot be created, the previous
/// behavior applies: Esc cancels via `HotkeyMonitor` and also reaches the app. If macOS disables the tap
/// because of a timeout or user input, it is re-enabled immediately (while active).
/// With "Secure Keyboard Entry" (password field) the tap sees nothing - then likewise as before.
final class EscapeTap {
    /// Called on the main thread after an Esc was swallowed.
    var onEscape: (() -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var isActive = false

    /// Turn on or off. On first enabling (and again after a failure) the tap is created.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        if active, tap == nil { create() }
        guard let tap = tap else {
            isActive = false   // no tap: Esc works as before via the monitor
            return
        }
        isActive = active
        CGEvent.tapEnable(tap: tap, enable: active)
    }

    private func create() {
        guard AXIsProcessTrusted() else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: escapeTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            NSLog("Utter: Esc event tap unavailable, Esc also reaches the front app")
            return
        }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: false)
        tap = port
        source = src
    }

    /// Runs on the main run loop. Returns nil to swallow the event.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if isActive, let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard isActive, type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 53 else {
            return Unmanaged.passUnretained(event)
        }
        // Do not work inside the tap itself (otherwise the timeout looms): afterwards on the main thread.
        DispatchQueue.main.async { [weak self] in self?.onEscape?() }
        return nil
    }

    deinit {
        if let tap = tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
    }
}

/// C callback of the tap (no captures); `userInfo` is the `EscapeTap`.
private let escapeTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo = userInfo else { return Unmanaged.passUnretained(event) }
    let me = Unmanaged<EscapeTap>.fromOpaque(userInfo).takeUnretainedValue()
    return me.handle(type: type, event: event)
}
