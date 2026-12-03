import AppKit

/// Beobachtet systemweit die gewählte Push-to-talk-Taste (braucht Bedienungshilfen-Zugriff).
final class HotkeyMonitor {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onKeyDown: ((UInt16) -> Void)?
    /// Bei JEDEM flagsChanged-Ereignis (global und lokal), auch außerhalb einer Aufnahme –
    /// `ModeTracker` braucht den vollständigen Verlauf, damit ein vorher gehaltenes ⇧ nicht zählt.
    var onModifiers: ((Mods) -> Void)?

    /// Bei Änderung wird der Monitor neu gestartet (Zustand zurückgesetzt).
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
        // Lokal: Esc / Tastenkombinationen sollen auch im eigenen Einrichtungsfenster ankommen.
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
        // Geräteabhängige Bits (IOKit NX_DEVICERALTKEYMASK / NX_DEVICERCMDKEYMASK)
        if f.rawValue & 0x40 != 0 { m.insert(.rightOption) }
        if f.rawValue & 0x10 != 0 { m.insert(.rightCommand) }
        return m
    }

    private func handleFlags(_ e: NSEvent) {
        let mods = HotkeyMonitor.mods(from: e.modifierFlags)
        // Zuerst die Modifier melden (vor einem möglichen Aufnahmestart durch dasselbe Ereignis).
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
