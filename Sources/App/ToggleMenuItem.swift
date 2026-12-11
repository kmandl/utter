import AppKit

/// A checkbox-style menu item that toggles without closing the menu.
///
/// A normal `NSMenuItem` closes its menu on click. An item with a custom `view` keeps the menu open,
/// so several settings can be switched in a row; clicking outside the menu closes it as usual.
enum ToggleMenuItem {
    static func make(title: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = ToggleMenuItemView(title: title, isOn: isOn, onToggle: onToggle)
        return item
    }
}

/// Draws like a standard menu item (checkmark, title, rounded highlight) and toggles on mouse-up.
final class ToggleMenuItemView: NSView {
    private let title: String
    private var isOn: Bool
    private let onToggle: (Bool) -> Void
    private var hovering = false

    private static let height: CGFloat = 22
    private static let checkColumn: CGFloat = 22
    private static let font = NSFont.menuFont(ofSize: 0)

    init(title: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        self.title = title
        self.isOn = isOn
        self.onToggle = onToggle
        let textWidth = (title as NSString).size(withAttributes: [.font: Self.font]).width
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(textWidth) + Self.checkColumn + 24, height: Self.height))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        setAccessibilityValue(NSNumber(value: isOn))
    }

    required init?(coder: NSCoder) { nil }

    private var highlighted: Bool { hovering || (enclosingMenuItem?.isHighlighted ?? false) }

    override func draw(_ dirtyRect: NSRect) {
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 4, yRadius: 4).fill()
        }
        let color: NSColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        if isOn, let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) {
            let tinted = check.copy() as! NSImage
            tinted.lockFocus()
            color.set()
            NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
            tinted.unlockFocus()
            let y = (bounds.height - tinted.size.height) / 2
            tinted.draw(at: NSPoint(x: 10, y: y), from: .zero, operation: .sourceOver, fraction: 1)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: color]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: Self.checkColumn, y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        isOn.toggle()
        setAccessibilityValue(NSNumber(value: isOn))
        onToggle(isOn)
        needsDisplay = true
    }
}
