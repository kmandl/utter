import AppKit
import AVFoundation
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let recorder = Recorder()
    private let groq = GroqClient()
    private lazy var keys = HotkeyMonitor(hotkey: settings.hotkey)
    private var overlay: Overlay!
    private var statusItem: NSStatusItem!

    private let tracker = PressTracker()
    private var revealed = false
    private var revealWork: DispatchWorkItem?
    private var lastText: String?
    private var trustTimer: Timer?
    private var onboarding: OnboardingWindowController?
    /// Beendet eine Aufnahme nach `PressTracker.maxRecordingDuration` automatisch.
    private var maxDurationTimer: Timer?

    /// Wohin das Diktat gehört: die App, die beim Beenden der Aufnahme vorne war.
    private struct PasteTarget {
        let pid: pid_t?
        let bundleID: String?
        let appName: String?
    }

    // MARK: Start

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.lang = Lang.detect(Locale.preferredLanguages)
        Recorder.removeLeftoverFiles()   // Aufnahmen, die ein Absturz o. Ä. liegen gelassen hat
        installEditMenu()

        overlay = Overlay()
        overlay.levelProvider = { [weak self] in self?.recorder.level() ?? 0 }
        overlay.onClick = { [weak self] in self?.pillClicked() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()

        keys.onPress = { [weak self] in self?.handle(self?.tracker.press(at: AppDelegate.now()) ?? .none) }
        keys.onRelease = { [weak self] in self?.handle(self?.tracker.release(at: AppDelegate.now()) ?? .none) }
        keys.onKeyDown = { [weak self] code in
            guard let self = self else { return }
            self.handle(self.tracker.otherKey(code, keyHeld: self.keys.isDown))
        }
        keys.start()

        // Berechtigungen fragt der Einrichtungs-Assistent einzeln ab; hier nur still prüfen.
        checkAccessibility(prompt: false)

        if !settings.onboardingDone || settings.apiKey == nil || !AXIsProcessTrusted() {
            DispatchQueue.main.async { [weak self] in self?.showSetup() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        maxDurationTimer?.invalidate()
        recorder.cancel()
        Recorder.removeLeftoverFiles()
    }

    /// Ohne Bearbeiten-Menü funktioniert ⌘V in Textfeldern (Textfelder im Einrichtungs-Assistenten) nicht.
    private func installEditMenu() {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: L10n.t(.editMenu))
        edit.addItem(withTitle: L10n.t(.cut), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L10n.t(.copy), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L10n.t(.paste), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L10n.t(.selectAll), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    private func checkAccessibility(prompt: Bool) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { return }
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() {
                t.invalidate()
                self?.keys.restart()
                self?.updateStatusIcon()
            }
        }
    }

    // MARK: Tastenlogik
    // fn halten → sprechen → loslassen = einfügen
    // fn 2× tippen = freihändig aufnehmen, fn 1× tippen (oder Klick auf die Leiste) = fertig, Esc = abbrechen

    // Entscheidungen trifft PressTracker (Sources/Core); hier wird nur die Aktion ausgeführt.
    // Freihändig (Doppeltippen/Klick): PressTracker meldet .start(handsFree: true), die App zeigt
    // die Leiste sofort. Beim Halten plant die App nach tapThreshold revealDue(at:).

    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pillClicked() { handle(tracker.click()) }

    private func handle(_ action: PressAction) {
        switch action {
        case .none: break
        case .start(let handsFree): startRecording(handsFree: handsFree)
        case .reveal: reveal()
        case .finish: finishRecording()
        case .cancel(let audible): cancelRecording(audible: audible)
        }
    }

    private func reveal() {
        revealed = true
        overlay.set(.recording)
        play("Tink")
    }

    // MARK: Aufnahme

    private func startRecording(handsFree: Bool) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) != .denied else {
            tracker.reset()
            overlay.showMessage(L10n.t(.msgMicDenied))
            return
        }
        do { try recorder.start() } catch {
            tracker.reset()
            overlay.showMessage(L10n.t(.msgMicUnavailable))
            return
        }
        revealed = false
        revealWork?.cancel()
        startMaxDurationTimer()
        if handsFree {
            reveal()
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.handle(self.tracker.revealDue(at: AppDelegate.now()))
            }
            revealWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + tracker.tapThreshold, execute: work)
        }
    }

    /// Nach `PressTracker.maxRecordingDuration` die Aufnahme normal beenden (verarbeiten und einfügen).
    private func startMaxDurationTimer() {
        maxDurationTimer?.invalidate()
        let t = Timer(timeInterval: PressTracker.maxRecordingDuration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.maxDurationTimer = nil
            self.handle(self.tracker.timeLimitReached())
        }
        RunLoop.main.add(t, forMode: .common)   // läuft auch, während ein Menü offen ist
        maxDurationTimer = t
    }

    private func stopMaxDurationTimer() {
        maxDurationTimer?.invalidate()
        maxDurationTimer = nil
    }

    private func cancelRecording(audible: Bool) {
        revealWork?.cancel()
        stopMaxDurationTimer()
        let wasVisible = revealed
        recorder.cancel()
        revealed = false
        overlay.set(.idle)
        if audible && wasVisible { play("Funk", volume: 0.2) }
    }

    private func finishRecording() {
        // Ziel-App sofort merken – bevor irgendetwas (z. B. ein Schlüsselbund-Dialog) den Fokus ändern kann.
        let front = NSWorkspace.shared.frontmostApplication
        let target = PasteTarget(pid: front?.processIdentifier, bundleID: front?.bundleIdentifier,
                                 appName: front?.localizedName)
        revealWork?.cancel()
        stopMaxDurationTimer()
        revealed = false
        guard let rec = recorder.stop() else {
            overlay.set(.idle); return
        }
        play("Pop")

        if rec.duration < 0.35 || rec.peak < 0.1 {
            try? FileManager.default.removeItem(at: rec.url)
            if rec.duration >= 0.35 { overlay.showMessage(L10n.t(.msgNothingHeard)) } else { overlay.set(.idle) }
            return
        }
        guard let key = settings.apiKey else {
            try? FileManager.default.removeItem(at: rec.url)
            overlay.showMessage(L10n.t(.msgNoAPIKey))
            return
        }

        tracker.processingStarted()
        overlay.set(.processing)

        let vocab = settings.vocabulary
        let lang: String? = settings.language == "auto" ? nil : settings.language
        let prompt: String? = vocab.isEmpty ? nil : String(vocab.joined(separator: ", ").prefix(600))
        let cleanup = settings.cleanupEnabled
        let llm = settings.cleanupModel

        groq.transcribe(fileURL: rec.url, apiKey: key, model: settings.transcriptionModel,
                        language: lang, prompt: prompt) { [weak self] result in
            DispatchQueue.main.async {
                try? FileManager.default.removeItem(at: rec.url)
                guard let self = self else { return }
                switch result {
                case .failure(let e):
                    self.fail(e)
                case .success(let raw):
                    let text = TextFilter.clean(raw)
                    if text.isEmpty {
                        self.tracker.processingEnded()
                        self.overlay.showMessage(L10n.t(.msgNothingRecognized))
                        return
                    }
                    guard cleanup else { self.deliver(text, to: target); return }
                    self.cleanupText(text, target: target, vocab: vocab, apiKey: key,
                                     model: llm, mayRetry: true)
                }
            }
        }
    }

    /// Aufräumen mit einmaligem Wechsel auf das Ausweichmodell bei 429; sonst Rohtext einfügen.
    private func cleanupText(_ text: String, target: PasteTarget, vocab: [String], apiKey: String,
                             model: CleanupModel, mayRetry: Bool) {
        groq.cleanup(text: text, appName: target.appName, vocabulary: vocab,
                     apiKey: apiKey, model: model.rawValue) { [weak self] r in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch r {
                case .success(let c):
                    self.deliver(TextFilter.plausible(cleaned: c, raw: text) ? c : text, to: target)
                case .failure(let e):
                    if mayRetry, let g = e as? GroqError, case .http(429, _) = g,
                       let next = ModelPolicy.fallback(afterHTTPStatus: 429, from: model) {
                        self.cleanupText(text, target: target, vocab: vocab, apiKey: apiKey,
                                         model: next, mayRetry: false)
                    } else {
                        self.deliver(text, to: target)   // Aufräumen fehlgeschlagen → Rohtext
                    }
                }
            }
        }
    }

    private func deliver(_ text: String, to target: PasteTarget) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        tracker.processingEnded()

        // Inzwischen eine andere App vorne? Dann nicht einfügen; Text bleibt unter „Letzten Text kopieren“.
        let nowPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = target.pid, nowPID == pid else {
            lastText = AppDelegate.withTrailingSpace(trimmed)
            overlay.showMessage(L10n.t(.msgNotPastedAppChanged))
            return
        }

        // In Terminals keine Zeilenumbrüche einfügen (sonst würde sofort ein Befehl ausgeführt).
        let t = AppDelegate.withTrailingSpace(TerminalSafety.sanitize(trimmed, bundleID: target.bundleID))
        lastText = t
        Paster.paste(t)
        overlay.set(.idle)
    }

    /// Nach einem Satzende ein Leerzeichen anhängen, damit das nächste Diktat sauber anschließt.
    private static func withTrailingSpace(_ text: String) -> String {
        if let last = text.last, ".!?:".contains(last) { return text + " " }
        return text
    }

    /// Nur Statuscode bzw. Fehler-Domain/-Code protokollieren, nie Antworttexte (können Diktat enthalten).
    private static func logDescription(_ e: Error) -> String {
        if let g = e as? GroqError {
            switch g {
            case .http(let code, _): return "HTTP \(code)"
            case .parse: return "parse"
            }
        }
        let ns = e as NSError
        return "\(ns.domain) \(ns.code)"
    }

    private func fail(_ e: Error) {
        tracker.processingEnded()
        NSLog("Utter error: %@", AppDelegate.logDescription(e))
        var msg = L10n.t(.errGeneric)
        if let g = e as? GroqError, case .http(let code, _) = g {
            switch code {
            case 401: msg = L10n.t(.errInvalidKey)
            case 413: msg = L10n.t(.errTooLong)
            case 429: msg = L10n.t(.errRateLimit)
            default: msg = L10n.t(.errHTTP, String(code))
            }
        } else if (e as NSError).domain == NSURLErrorDomain {
            msg = L10n.t(.errOffline)
        }
        overlay.showMessage(msg)
    }

    private func play(_ name: String, volume: Float = 0.3) {
        guard settings.soundsEnabled, let s = NSSound(named: NSSound.Name(name)) else { return }
        s.stop()
        s.volume = volume
        s.play()
    }

    // MARK: Taste wählen

    /// Alle Texte zur Tastenwahl an einer Stelle.
    enum KeyText {
        static var menuTitle: String { L10n.t(.menuKey) }
        static var fnHint: String { L10n.t(.keyFnHint) }
        static func title(_ k: Hotkey) -> String {
            switch k {
            case .fn: return L10n.t(.keyFnTitle)
            case .rightOption: return L10n.t(.keyRightOptionTitle)
            case .rightCommand: return L10n.t(.keyRightCommandTitle)
            case .controlOption: return L10n.t(.keyControlOptionTitle)
            }
        }
        static func short(_ k: Hotkey) -> String {
            switch k {
            case .fn: return L10n.t(.keyFnShort)
            case .rightOption: return L10n.t(.keyRightOptionShort)
            case .rightCommand: return L10n.t(.keyRightCommandShort)
            case .controlOption: return L10n.t(.keyControlOptionShort)
            }
        }
    }

    @objc private func setHotkey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let k = Hotkey(rawValue: raw) else { return }
        applyHotkey(k)
    }

    /// Gemeinsamer Weg für Menü und Einrichtungs-Assistent.
    private func applyHotkey(_ k: Hotkey) {
        guard k != settings.hotkey else { return }
        // Laufende Aufnahme still verwerfen, Zustand zurücksetzen, Monitor mit neuer Taste starten.
        // Läuft gerade eine Transkription, nichts zurücksetzen (sonst überlappt sie mit einer neuen Aufnahme).
        if !tracker.isProcessing {
            if tracker.isRecording { cancelRecording(audible: false) }
            tracker.reset()
        }
        settings.hotkey = k
        keys.hotkey = k   // startet den Monitor neu
    }

    // MARK: Menüleiste

    private func updateStatusIcon() {
        let ok = settings.apiKey != nil && AXIsProcessTrusted()
        let name = ok ? "waveform" : "exclamationmark.triangle"
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Utter")
        img?.isTemplate = true
        statusItem.button?.image = img
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        updateStatusIcon()

        let keyName = KeyText.short(settings.hotkey)
        menu.addItem(info(L10n.t(.menuHoldToSpeak, keyName)))
        menu.addItem(info(L10n.t(.menuTapHint, keyName)))
        if settings.apiKey == nil { menu.addItem(info(L10n.t(.menuNoKeyWarning))) }
        if !AXIsProcessTrusted() { menu.addItem(info(L10n.t(.menuNoAccessWarning))) }
        menu.addItem(.separator())

        menu.addItem(item(L10n.t(.menuSetup), #selector(showSetup)))

        let cleanItem = NSMenuItem(title: L10n.t(.menuCleanup), action: nil, keyEquivalent: "")
        let cleanMenu = NSMenu()
        cleanMenu.autoenablesItems = false
        let on = settings.cleanupEnabled
        let offItem = item(L10n.t(.cleanupOff), #selector(setCleanup(_:)), checked: !on)
        offItem.representedObject = "off"
        cleanMenu.addItem(offItem)
        for (m, title) in [(CleanupModel.quality, L10n.t(.cleanupQuality)), (CleanupModel.volume, L10n.t(.cleanupVolume))] {
            let i = item(title, #selector(setCleanup(_:)), checked: on && settings.cleanupModel == m)
            i.representedObject = m.rawValue
            cleanMenu.addItem(i)
        }
        cleanItem.submenu = cleanMenu
        menu.addItem(cleanItem)

        let langItem = NSMenuItem(title: L10n.t(.menuLanguage), action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        langMenu.autoenablesItems = false
        for (code, title) in [("auto", L10n.t(.langAuto)), ("de", L10n.t(.langGerman)), ("en", L10n.t(.langEnglish))] {
            let i = item(title, #selector(setLanguage(_:)), checked: settings.language == code)
            i.representedObject = code
            langMenu.addItem(i)
        }
        langItem.submenu = langMenu
        menu.addItem(langItem)

        let keyItem = NSMenuItem(title: KeyText.menuTitle, action: nil, keyEquivalent: "")
        let keyMenu = NSMenu()
        keyMenu.autoenablesItems = false
        for k in Hotkey.allCases {
            let i = item(KeyText.title(k), #selector(setHotkey(_:)), checked: settings.hotkey == k)
            i.representedObject = k.rawValue
            keyMenu.addItem(i)
        }
        if settings.hotkey == .fn {
            keyMenu.addItem(.separator())
            keyMenu.addItem(info(KeyText.fnHint))
        }
        keyItem.submenu = keyMenu
        menu.addItem(keyItem)

        menu.addItem(item(L10n.t(.menuSounds), #selector(toggleSounds), checked: settings.soundsEnabled))
        menu.addItem(item(L10n.t(.menuAlwaysShowBar), #selector(toggleBar), checked: settings.alwaysShowBar))
        menu.addItem(item(L10n.t(.menuEditDictionary), #selector(openDictionary)))
        let copyLast = item(L10n.t(.menuCopyLast), #selector(copyLastText))
        copyLast.isEnabled = lastText != nil
        menu.addItem(copyLast)
        menu.addItem(.separator())

        menu.addItem(item(L10n.t(.menuOpenAccessibility), #selector(openAccessibility)))
        if #available(macOS 13.0, *) {
            menu.addItem(item(L10n.t(.menuLaunchAtLogin), #selector(toggleLogin),
                              checked: SMAppService.mainApp.status == .enabled))
        }
        menu.addItem(.separator())
        menu.addItem(item(L10n.t(.menuQuit), #selector(quit)))
    }

    private func info(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, _ action: Selector, checked: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.state = checked ? .on : .off
        i.isEnabled = true
        return i
    }

    @objc private func showSetup() {
        if onboarding == nil {
            onboarding = OnboardingWindowController(
                settings: settings,
                onFinish: { [weak self] in
                    guard let self = self else { return }
                    self.updateStatusIcon()
                    self.overlay.showMessage(L10n.t(.msgSavedHint, KeyText.short(self.settings.hotkey)))
                },
                onHotkeyChange: { [weak self] k in self?.applyHotkey(k) },
                onRequestAccessibility: { [weak self] in self?.openAccessibility() })
            onboarding?.onClose = { [weak self] in self?.updateStatusIcon() }
        }
        onboarding?.show()
    }

    @objc private func setCleanup(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        if let m = CleanupModel(rawValue: raw) {
            settings.cleanupModel = m
            settings.cleanupEnabled = true
        } else {
            settings.cleanupEnabled = false
        }
    }
    @objc private func toggleSounds() { settings.soundsEnabled.toggle() }
    @objc private func toggleBar() {
        settings.alwaysShowBar.toggle()
        overlay.setShowIdle(settings.alwaysShowBar)
    }
    @objc private func setLanguage(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { settings.language = code }
    }
    @objc private func openDictionary() { NSWorkspace.shared.open(settings.dictionaryURL) }
    @objc private func copyLastText() {
        guard let t = lastText else { return }
        // Nur auf diesem Mac (nicht über die universelle Zwischenablage teilen).
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(t, forType: .string)
    }
    @objc private func openAccessibility() {
        checkAccessibility(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func toggleLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
                else { try SMAppService.mainApp.register() }
            } catch {
                overlay.showMessage(L10n.t(.msgLoginFailed))
            }
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
