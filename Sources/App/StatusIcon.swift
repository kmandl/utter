import AppKit

/// Menu-bar icon: the app icon's three sound arcs forming a "U", drawn as a vector template image
/// (macOS tints it for light/dark menu bars and the highlighted state).
enum StatusIcon {
    static func arcs(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width / 18
            let lineWidth = 1.6 * s
            let radii: [CGFloat] = [2.35, 4.9, 7.4].map { $0 * s }
            let outer = radii.last! + lineWidth / 2
            // Vertically centered: the arms end at the top, the bowl reaches down by `outer`.
            let center = NSPoint(x: rect.midX, y: rect.midY + outer / 2)
            NSColor.black.setStroke()
            for r in radii {
                let path = NSBezierPath()
                path.appendArc(withCenter: center, radius: r, startAngle: 180, endAngle: 360, clockwise: false)
                path.lineWidth = lineWidth
                path.lineCapStyle = .butt
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Utter"
        return image
    }
}
