import AppKit
import AVFoundation
import ApplicationServices

/// Einrichtungs-Assistent: ein Fenster, vier Zeilen (Key, Mikrofon, Bedienungshilfen, Taste).
/// Die Haken werden per Timer jede Sekunde aktualisiert, damit Berechtigungen ohne Neustart erkannt werden.
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let settings: Settings
    private let onFinish: () -> Void
    private let onHotkeyChange: ((Hotkey) -> Void)?
    private let onRequestAccessibility: (() -> Void)?
    /// Wird bei jedem Schließen des Fensters aufgerufen (auch über den roten Knopf).
    var onClose: (() -> Void)?

    private var timer: Timer?
    private var keyPresent = false   // Schlüsselbund nur beim Öffnen und nach „Speichern“ lesen

    // Zeile 1: Key
    private let keyIcon = NSImageView()
    private let keyField = NSSecureTextField()
    private let keyError = NSTextField(wrappingLabelWithString: "")
    private var rootStack: NSStackView?
    // Zeile 2: Mikrofon
    private let micIcon = NSImageView()
    private let micButton = NSButton()
    // Zeile 3: Bedienungshilfen
    private let accIcon = NSImageView()
    private let accButton = NSButton()
    // Zeile 4: Taste
    private let keyChoiceIcon = NSImageView()
    private let keyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let fnHint = NSTextField(wrappingLabelWithString: "")
    private let fnButton = NSButton()

    private let doneButton = NSButton()
    private let keys = Array(Hotkey.allCases)

    private static let groqKeysURL = "https://console.groq.com/keys"
    private static let micSettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
    private static let accSettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    private static let keyboardSettingsURL = "x-apple.systempreferences:com.apple.preference.keyboard"

    /// - Parameters:
    ///   - settings: gemeinsame Einstellungen (API-Key, Taste, `onboardingDone`).
    ///   - onFinish: wird nach „Fertig“ aufgerufen (Fenster ist dann schon geschlossen).
    ///   - onHotkeyChange: Zusatz-Parameter; wird bei Tastenwahl aufgerufen, damit die App den Monitor
    ///     neu startet. Ohne Angabe wird nur `settings.hotkey` gesetzt.
    ///   - onRequestAccessibility: Zusatz-Parameter; öffnet Abfrage + Einstellungen der Bedienungshilfen
    ///     (die App startet dabei ihren Überwachungs-Timer). Ohne Angabe: eigene Standardlogik.
    init(settings: Settings,
         onFinish: @escaping () -> Void,
         onHotkeyChange: ((Hotkey) -> Void)? = nil,
         onRequestAccessibility: (() -> Void)? = nil) {
        self.settings = settings
        self.onFinish = onFinish
        self.onHotkeyChange = onHotkeyChange
        self.onRequestAccessibility = onRequestAccessibility

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 400),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = L10n.t(.obWindowTitle)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildUI(in: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Anzeigen

    func show() {
        keyPresent = settings.apiKey != nil
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)   // läuft auch während Menü/Popup offen sind
        timer = t
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        onClose?()
    }

    // MARK: Aufbau

    private func buildUI(in window: NSWindow) {
        keyField.placeholderString = "gsk_…"
        keyField.translatesAutoresizingMaskIntoConstraints = false
        keyField.widthAnchor.constraint(equalToConstant: 200).isActive = true

        let save = button(L10n.t(.obKeySave), #selector(saveKey))
        let get = button(L10n.t(.obKeyGet), #selector(getKey))
        let keyButtons = NSStackView(views: [save, get])
        keyButtons.orientation = .horizontal
        keyButtons.spacing = 6
        keyError.stringValue = L10n.t(.obKeySaveFailed)
        keyError.font = NSFont.systemFont(ofSize: 11)
        keyError.textColor = .systemRed
        keyError.preferredMaxLayoutWidth = 200
        keyError.isHidden = true
        let keyControls = controlColumn([keyField, keyButtons, keyError])

        setTitle(micButton, L10n.t(.obAllow), #selector(micAction))
        setTitle(accButton, L10n.t(.obOpenSettings), #selector(accAction))
        setTitle(fnButton, L10n.t(.obOpenKeyboard), #selector(openKeyboard))

        keyPopup.removeAllItems()
        keyPopup.addItems(withTitles: keys.map { AppDelegate.KeyText.title($0) })
        keyPopup.target = self
        keyPopup.action = #selector(keyChosen)
        keyPopup.translatesAutoresizingMaskIntoConstraints = false
        keyPopup.widthAnchor.constraint(equalToConstant: 200).isActive = true
        fnHint.stringValue = AppDelegate.KeyText.fnHint
        fnHint.font = NSFont.systemFont(ofSize: 11)
        fnHint.textColor = .secondaryLabelColor
        fnHint.preferredMaxLayoutWidth = 250
        let keyChoiceControls = controlColumn([keyPopup, fnButton])

        setTitle(doneButton, L10n.t(.obDone), #selector(done))
        doneButton.bezelStyle = .rounded
        doneButton.keyEquivalent = "\r"

        let rows: [NSView] = [
            row(icon: keyIcon, title: L10n.t(.obKeyTitle), desc: L10n.t(.obKeyDesc), control: keyControls),
            row(icon: micIcon, title: L10n.t(.obMicTitle), desc: L10n.t(.obMicDesc), control: controlColumn([micButton])),
            row(icon: accIcon, title: L10n.t(.obAccTitle), desc: L10n.t(.obAccDesc), control: controlColumn([accButton])),
            row(icon: keyChoiceIcon, title: L10n.t(.obKeyChoiceTitle), desc: L10n.t(.obKeyChoiceDesc),
                control: keyChoiceControls, extra: fnHint),
        ]

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        doneButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let doneRow = NSStackView(views: [spacer, doneButton])
        doneRow.orientation = .horizontal
        doneRow.distribution = .fill

        let root = NSStackView(views: rows + [doneRow])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        root.translatesAutoresizingMaskIntoConstraints = false
        root.widthAnchor.constraint(equalToConstant: 620).isActive = true
        // Jede Zeile füllt die Breite.
        for v in rows + [doneRow] {
            v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true
        }

        rootStack = root
        let content = NSView()
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
        ])
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        window.setContentSize(root.fittingSize)
    }

    /// Fenstergröße an den Inhalt anpassen (z. B. wenn die Fehlerzeile erscheint).
    private func fitWindow() {
        guard let window = window, let root = rootStack else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        window.setContentSize(root.fittingSize)
    }

    /// Eine Zeile: Status-Symbol | Titel + Beschreibung | Bedienelemente.
    private func row(icon: NSImageView, title: String, desc: String, control: NSView, extra: NSView? = nil) -> NSStackView {
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let t = NSTextField(labelWithString: title)
        t.font = NSFont.boldSystemFont(ofSize: 13)
        let d = NSTextField(wrappingLabelWithString: desc)
        d.font = NSFont.systemFont(ofSize: 11)
        d.textColor = .secondaryLabelColor
        d.preferredMaxLayoutWidth = 250
        var parts: [NSView] = [t, d]
        if let e = extra { parts.append(e) }
        let text = NSStackView(views: parts)
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        text.translatesAutoresizingMaskIntoConstraints = false
        let tw = text.widthAnchor.constraint(equalToConstant: 250)
        tw.priority = .defaultHigh   // nicht zwingend, damit lange Steuerelemente keinen Konflikt erzeugen
        tw.isActive = true

        let r = NSStackView(views: [icon, text, control])
        r.orientation = .horizontal
        r.alignment = .top
        r.spacing = 10
        return r
    }

    private func controlColumn(_ views: [NSView]) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 6
        return s
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton()
        setTitle(b, title, action)
        return b
    }

    private func setTitle(_ b: NSButton, _ title: String, _ action: Selector) {
        b.title = title
        b.bezelStyle = .rounded
        b.target = self
        b.action = action
    }

    // MARK: Status

    private func micStatus() -> AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    private func setIcon(_ view: NSImageView, ok: Bool) {
        let name = ok ? "checkmark.circle.fill" : "circle"
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.image = img
        view.contentTintColor = ok ? .systemGreen : .tertiaryLabelColor
    }

    private func refresh() {
        let keyOK = keyPresent
        let mic = micStatus()
        let micOK = mic == .authorized
        let accOK = AXIsProcessTrusted()

        setIcon(keyIcon, ok: keyOK)
        setIcon(micIcon, ok: micOK)
        setIcon(accIcon, ok: accOK)
        setIcon(keyChoiceIcon, ok: true)

        keyField.placeholderString = keyOK ? "••••••••" : "gsk_…"

        micButton.isEnabled = !micOK
        let micDenied = mic == .denied || mic == .restricted
        micButton.title = micDenied ? L10n.t(.obOpenSettings) : L10n.t(.obAllow)
        accButton.isEnabled = !accOK

        if let i = keys.firstIndex(of: settings.hotkey), keyPopup.indexOfSelectedItem != i {
            keyPopup.selectItem(at: i)
        }
        let isFn = settings.hotkey == .fn
        fnHint.isHidden = !isFn
        fnButton.isHidden = !isFn

        doneButton.isEnabled = keyOK && micOK && accOK
    }

    // MARK: Aktionen

    @objc private func saveKey() {
        let v = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        let saved = settings.saveAPIKey(v)
        keyPresent = settings.apiKey != nil
        if saved {
            keyField.stringValue = ""
        }
        // Bei Fehler: Hinweis zeigen; der eingegebene Key bleibt für einen neuen Versuch stehen.
        keyError.isHidden = saved
        fitWindow()
        refresh()
    }

    @objc private func getKey() { open(Self.groqKeysURL) }

    @objc private func micAction() {
        switch micStatus() {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }   // Timer erkennt das Ergebnis
        case .denied, .restricted:
            open(Self.micSettingsURL)
        default:
            break
        }
    }

    @objc private func accAction() {
        if let f = onRequestAccessibility {
            f()
        } else {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            open(Self.accSettingsURL)
        }
    }

    @objc private func keyChosen() {
        let i = keyPopup.indexOfSelectedItem
        guard i >= 0, i < keys.count else { return }
        if let f = onHotkeyChange { f(keys[i]) } else { settings.hotkey = keys[i] }
        refresh()
    }

    @objc private func openKeyboard() { open(Self.keyboardSettingsURL) }

    @objc private func done() {
        guard doneButton.isEnabled else { return }
        settings.onboardingDone = true
        close()
        onFinish()
    }

    private func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
}
