import AppKit

enum OverlayState: Equatable {
    case idle
    case recording
    case processing
    /// Processing dots with a short text next to them (e.g. "Sending 2/5 …" while sending saved recordings).
    case progress(String)
    case message(String)
}

/// Window that never takes focus – so the cursor stays in your app.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The small pill at the bottom center of the screen.
final class Overlay {
    private let panel: OverlayPanel
    private let view: PillView
    private var messageToken = 0

    var onClick: (() -> Void)? {
        get { view.onClick }
        set { view.onClick = newValue }
    }
    var levelProvider: (() -> Float)? {
        get { view.levelProvider }
        set { view.levelProvider = newValue }
    }

    init() {
        let size = NSSize(width: 380, height: 64)
        panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true

        view = PillView(frame: NSRect(origin: .zero, size: size))
        view.showIdle = Settings.shared.alwaysShowBar
        panel.contentView = view

        reposition()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }
    }

    func set(_ state: OverlayState) {
        messageToken += 1
        reposition()
        // The mode text belongs only to the running recording.
        if state != .recording { view.modeLabel = nil }
        view.state = state
        panel.orderFrontRegardless()
    }

    func showMessage(_ text: String) {
        showMessage(text, thenRestore: { .idle })
    }

    /// Like `showMessage(_:)`, but for `duration` seconds.
    func showMessage(_ text: String, duration: TimeInterval) {
        showMessage(text, duration: duration, thenRestore: { .idle })
    }

    /// Show a message briefly and then return to the state that `restore` then returns
    /// (e.g. the processing dots again if processing is still going on). A later
    /// `set(_:)`/`showMessage` wins: then nothing is restored.
    func showMessage(_ text: String, duration: TimeInterval = 2.6,
                     thenRestore restore: @escaping () -> OverlayState) {
        set(.message(text))
        let token = messageToken
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self = self, self.messageToken == token else { return }
            self.view.state = restore()
        }
    }

    func setShowIdle(_ show: Bool) { view.showIdle = show }

    /// Is a message currently being shown?
    var isShowingMessage: Bool {
        if case .message = view.state { return true }
        return false
    }

    /// Persistent text in the small bar while idle (e.g. "Offline"); nil = none.
    /// Only shown when "Always show bar" is on; the bar becomes wider for it.
    func setIdleStatus(_ text: String?) { view.idleStatus = text }

    /// Short mode text to the right of the waveform (e.g. "Prompt", "→ EN"); nil = none.
    /// Only shown in the recording state; any other `set(_:)` clears it.
    func setModeLabel(_ text: String?) { view.modeLabel = text }

    /// Bottom center of the screen where the mouse currently is (above the Dock).
    func reposition() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let vf = screen?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: (vf.midX - size.width / 2).rounded(), y: vf.minY + 4))
    }
}

final class PillView: NSView {
    var onClick: (() -> Void)?
    var levelProvider: (() -> Float)?

    var state: OverlayState = .idle {
        didSet {
            if state == .recording { levels = Array(repeating: 0, count: levels.count) }
            startTimer()
        }
    }
    var showIdle = true { didSet { startTimer() } }
    /// Mode text next to the waveform (only for `.recording`); the pill becomes wider for it.
    var modeLabel: String? { didSet { if modeLabel != oldValue { startTimer() } } }
    /// Text in the idle bar (only for `.idle` and `showIdle`); the pill becomes wider for it.
    var idleStatus: String? { didSet { if idleStatus != oldValue { startTimer() } } }

    private var hovering = false
    private var curW: CGFloat = 38
    private var curH: CGFloat = 8
    private var curA: CGFloat = 0
    private var levels = [CGFloat](repeating: 0, count: 15)
    private var phase: CGFloat = 0
    private var timer: Timer?
    private let bottomInset: CGFloat = 8
    private let barW: CGFloat = 3
    private let barGap: CGFloat = 3.5
    /// Gap between waveform and mode text.
    private let labelGap: CGFloat = 10
    /// Width of the pill without mode text, or maximum width with text.
    private let recordingBaseW: CGFloat = 132
    private let maxPillW: CGFloat = 370
    /// Height of the idle bar with text, or inner padding left+right.
    private let idleStatusH: CGFloat = 22
    private let idleStatusPad: CGFloat = 24
    /// Width of the three processing dots (diameter 6, center spacing 12).
    private let dotsW: CGFloat = 30

    override init(frame: NSRect) {
        super.init(frame: frame)
        startTimer()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        let r = NSRect(x: bounds.midX - 45, y: 0, width: 90, height: 36)
        addTrackingArea(NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; startTimer() }
    override func mouseExited(with event: NSEvent) { hovering = false; startTimer() }
    override func mouseDown(with event: NSEvent) {
        if pillRect().insetBy(dx: -6, dy: -6).contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }

    // MARK: Animation

    private func target() -> (w: CGFloat, h: CGFloat, a: CGFloat) {
        switch state {
        case .idle:
            if showIdle, let status = idleStatus {
                let w = min(maxPillW, textSize(status).width + idleStatusPad)
                return hovering ? (w + 6, idleStatusH + 2, 1) : (w, idleStatusH, 0.85)
            }
            if hovering { return (58, 16, 1) }
            return showIdle ? (38, 8, 0.75) : (38, 8, 0)
        case .recording:
            guard let label = modeLabel else { return (recordingBaseW, 34, 1) }
            return (min(maxPillW, recordingBaseW + labelGap + textSize(label).width), 34, 1)
        case .processing:
            return (recordingBaseW, 34, 1)
        case .progress(let t):
            return (min(maxPillW, dotsW + labelGap + textSize(t).width + 36), 34, 1)
        case .message(let t):
            return (min(370, textSize(t).width + 36), 34, 1)
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let t = target()
        let k: CGFloat = 0.22
        curW += (t.w - curW) * k
        curH += (t.h - curH) * k
        curA += (t.a - curA) * k
        phase += 0.12

        if state == .recording, let lvl = levelProvider?() {
            let jitter = CGFloat.random(in: 0.75...1.0)
            levels.removeFirst()
            levels.append(CGFloat(lvl) * jitter)
        }

        let settled = abs(t.w - curW) < 0.3 && abs(t.h - curH) < 0.3 && abs(t.a - curA) < 0.005
        let animatedContent = state == .recording || state == .processing || isProgress
        if settled && !animatedContent {
            curW = t.w; curH = t.h; curA = t.a
            timer?.invalidate()
            timer = nil
        }
        needsDisplay = true
    }

    private var isProgress: Bool {
        if case .progress = state { return true }
        return false
    }

    // MARK: Drawing

    private func pillRect() -> NSRect {
        NSRect(x: bounds.midX - curW / 2, y: bottomInset, width: curW, height: curH)
    }

    private func textAttributes(alpha: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
         .foregroundColor: NSColor(calibratedWhite: 1, alpha: alpha)]
    }
    private func textSize(_ s: String) -> NSSize {
        (s as NSString).size(withAttributes: textAttributes(alpha: 1))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard curA > 0.01 else { return }
        let r = pillRect()
        let path = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor(calibratedWhite: 0.07, alpha: 0.9 * curA).setFill()
        path.fill()
        NSColor(calibratedWhite: 1, alpha: 0.25 * curA).setStroke()
        path.lineWidth = 1
        path.stroke()

        // Idle with status text (e.g. "Offline"): smaller pill, its own fade-in threshold.
        if state == .idle {
            guard showIdle, let status = idleStatus else { return }
            let a = max(0, min(1, (curH - 14) / 8)) * curA
            guard a > 0.02 else { return }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            path.addClip()
            let size = textSize(status)
            let p = NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
            (status as NSString).draw(at: p, withAttributes: textAttributes(alpha: a))
            return
        }

        // Only fade in the content once the pill is large enough
        let contentAlpha = max(0, min(1, (curH - 20) / 14)) * curA
        guard contentAlpha > 0.02 else { return }

        switch state {
        case .recording:
            // Clip the content to the pill (while it widens, the text would otherwise briefly stick out).
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            path.addClip()
            let n = levels.count
            let gap = barGap
            let total = CGFloat(n) * barW + CGFloat(n - 1) * gap
            var labelSize = NSSize.zero
            if let label = modeLabel { labelSize = textSize(label) }
            let labelW: CGFloat = modeLabel == nil ? 0 : labelGap + labelSize.width
            let start = r.midX - (total + labelW) / 2
            var x = start
            let maxH = r.height - 12
            for (i, lvl) in levels.enumerated() {
                // slightly taller toward the center – looks livelier
                let center = 1 - abs(CGFloat(i) - CGFloat(n - 1) / 2) / CGFloat(n) * 0.6
                let h = max(3, min(maxH, lvl * maxH * 1.4 * center))
                let bar = NSRect(x: x, y: r.midY - h / 2, width: barW, height: h)
                NSColor(calibratedWhite: 1, alpha: contentAlpha).setFill()
                NSBezierPath(roundedRect: bar, xRadius: barW / 2, yRadius: barW / 2).fill()
                x += barW + gap
            }
            if let label = modeLabel {
                let p = NSPoint(x: start + total + labelGap, y: r.midY - labelSize.height / 2)
                (label as NSString).draw(at: p, withAttributes: textAttributes(alpha: contentAlpha))
            }
        case .processing:
            drawDots(centerX: r.midX, midY: r.midY, alpha: contentAlpha)
        case .progress(let t):
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            path.addClip()
            let size = textSize(t)
            let start = r.midX - (dotsW + labelGap + size.width) / 2
            drawDots(centerX: start + dotsW / 2, midY: r.midY, alpha: contentAlpha)
            let p = NSPoint(x: start + dotsW + labelGap, y: r.midY - size.height / 2)
            (t as NSString).draw(at: p, withAttributes: textAttributes(alpha: contentAlpha))
        case .message(let t):
            let size = textSize(t)
            let p = NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
            (t as NSString).draw(at: p, withAttributes: textAttributes(alpha: contentAlpha))
        case .idle:
            break
        }
    }

    /// Three pulsing dots, centered around `centerX`.
    private func drawDots(centerX: CGFloat, midY: CGFloat, alpha: CGFloat) {
        for i in 0..<3 {
            let a = 0.25 + 0.75 * (0.5 + 0.5 * sin(phase * 1.3 - CGFloat(i) * 0.9))
            let d: CGFloat = 6
            let cx = centerX + CGFloat(i - 1) * 12
            let dot = NSRect(x: cx - d / 2, y: midY - d / 2, width: d, height: d)
            NSColor(calibratedWhite: 1, alpha: alpha * a).setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
    }
}
