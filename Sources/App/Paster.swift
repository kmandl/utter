import AppKit
import Carbon.HIToolbox

/// Fügt Text dort ein, wo gerade der Cursor steht: Zwischenablage setzen, ⌘V simulieren,
/// danach die alte Zwischenablage wiederherstellen.
enum Paster {
    static func paste(_ text: String) {
        let pb = NSPasteboard.general

        // alte Zwischenablage sichern
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }

        pb.clearContents()
        pb.setString(text, forType: .string)
        let ourChange = pb.changeCount

        let src = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        // nach dem Einfügen alte Zwischenablage zurück (nur wenn niemand sie inzwischen geändert hat)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard pb.changeCount == ourChange else { return }
            pb.clearContents()
            if !saved.isEmpty { pb.writeObjects(saved) }
        }
    }
}
