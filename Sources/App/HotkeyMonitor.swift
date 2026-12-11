import AppKit

/// Watches the chosen push-to-talk key system-wide (needs Accessibility access).
final class HotkeyMonitor {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onKeyDown: ((UInt16) -> Void)?
    /// On EVERY flagsChanged event (global and local), also outside a recording -
    /// `ModeTracker` needs the full history so that a previously held ⇧ does not count.
    var onModifiers: ((Mods) -> Void)?

    /// On change the monitor is restarted (state reset).
    var hotkey: Hotkey {
        didSet { if hotkey != oldValue { start() } }
    }
    private(set) var isDown = false
    private var monitors: [Any] = []

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
    }

    func start() {
        stop()
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] e in
            self?.handleFlags(e)
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] e in
            self?.handleFlags(e); return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            self?.onKeyDown?(e.keyCode)
        }) { monitors.append(m) }
        // Local: Esc / key combinations should also arrive in the app's own setup window.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            self?.onKeyDown?(e.keyCode); return e
        }) { monitors.append(m) }
    }

    func restart() { start() }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        isDown = false
    }

    private static func mods(from f: NSEvent.ModifierFlags) -> Mods {
        var m: Mods = []
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.function) { m.insert(.function) }
        if f.contains(.shift) { m.insert(.shift) }
        // Device-dependent bits (IOKit NX_DEVICERALTKEYMASK / NX_DEVICERCMDKEYMASK)
        if f.rawValue & 0x40 != 0 { m.insert(.rightOption) }
        if f.rawValue & 0x10 != 0 { m.insert(.rightCommand) }
        return m
    }

    private func handleFlags(_ e: NSEvent) {
        let mods = HotkeyMonitor.mods(from: e.modifierFlags)
        // Report modifiers first (before a possible recording start caused by the same event).
        onModifiers?(mods)
        guard let down = hotkey.isDown(keyCode: e.keyCode, mods: mods) else { return }
        if down && !isDown {
            isDown = true
            onPress?()
        } else if !down && isDown {
            isDown = false
            onRelease?()
        }
    }
}
