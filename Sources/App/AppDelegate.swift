import AppKit
import AVFoundation
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let recorder = Recorder()
    private let groq = GroqClient()
    private let pending = PendingStore()
    private let network = NetworkWatcher()
    private lazy var keys = HotkeyMonitor(hotkey: settings.hotkey)
    private var overlay: Overlay!
    private var statusItem: NSStatusItem!

    private let tracker = PressTracker()
    /// Ausgabe-Modus (Normal / Prompt / Übersetzen) der laufenden Aufnahme; bei Tastenwechsel neu angelegt.
    private var modes = ModeTracker(hotkey: Settings.shared.hotkey)
    /// Hinweis, der nach dem nächsten Einfügen gezeigt wird (z. B. Modus fehlgeschlagen → Rohtext).
    private var pendingNotice: String?
    private var cleanupFailureShown = false
    private var revealed = false
    private var revealWork: DispatchWorkItem?
    private var lastText: String?
    private var trustTimer: Timer?
    private var onboarding: OnboardingWindowController?
    /// UserDefaults-Schlüssel: Der System-Dialog für Bedienungshilfen wurde schon einmal angefordert.
    private static let axPromptedKey = "axPrompted"
    /// Beendet eine Aufnahme nach `PressTracker.maxRecordingDuration` automatisch.
    private var maxDurationTimer: Timer?

    /// Wohin das Diktat gehört: die App, die beim Beenden der Aufnahme vorne war.
    private struct PasteTarget {
        let pid: pid_t?
        let bundleID: String?
        let appName: String?
    }

    /// Zwischenstand beim Senden gespeicherter Aufnahmen.
    private struct PendingBatch {
        /// Erkannte Texte, in Reihenfolge.
        var texts: [String] = []
        /// Erfolgreich verarbeitete Dateien – erst nach `deliver()` löschen (sonst Datenverlust bei Absturz).
        var done: [URL] = []
        /// Letzter vorübergehender Fehler: mindestens eine Aufnahme bleibt gespeichert.
        var keptError: Error?
        /// Letzter dauerhafter Fehler: diese Aufnahme wurde gelöscht.
        var discardedError: Error?
    }

    // MARK: Start

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.lang = Lang.detect(Locale.preferredLanguages)
        Recorder.removeLeftoverFiles()   // Aufnahmen, die ein Absturz o. Ä. liegen gelassen hat
        pending.removeExpired()          // aufbewahrte Aufnahmen älter als 7 Tage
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

        keys.onPress = { [weak self] in
            guard let self = self else { return }
            // Während der Verarbeitung startet keine Aufnahme (PressTracker meldet .none) – Bescheid geben.
            let busy = self.tracker.isProcessing
            self.handle(self.tracker.press(at: AppDelegate.now()))
            if busy { self.showBusy() }
        }
        keys.onRelease = { [weak self] in self?.handle(self?.tracker.release(at: AppDelegate.now()) ?? .none) }
        keys.onKeyDown = { [weak self] code in
            guard let self = self else { return }
            self.handle(self.tracker.otherKey(code, keyHeld: self.keys.isDown))
        }
        // Jede Modifier-Änderung weitergeben, auch ohne Aufnahme (sonst zählte ein vorher gehaltenes ⇧).
        keys.onModifiers = { [weak self] mods in
            guard let self = self else { return }
            if self.modes.modifiersChanged(mods, recording: self.tracker.isRecording) != nil {
                self.updateModeLabel()
            }
        }
        keys.start()

        // Wieder online und Aufnahmen gespeichert → nur Hinweis, nichts automatisch senden.
        network.onBecameOnline = { [weak self] in
            guard let self = self else { return }
            guard !self.tracker.isRecording, !self.tracker.isProcessing, self.pending.count > 0 else { return }
            self.overlay.showMessage(L10n.t(.msgPendingReady))
        }
        network.start()

        // Berechtigungen fragt der Einrichtungs-Assistent einzeln ab; hier nur still prüfen.
        checkAccessibility(prompt: false)

        if !settings.onboardingDone || settings.apiKey == nil || !AXIsProcessTrusted() {
            DispatchQueue.main.async { [weak self] in self?.showSetup() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        network.stop()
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

    private func pillClicked() {
        let busy = tracker.isProcessing
        handle(tracker.click())
        if busy { showBusy() }
    }

    /// Taste/Klick während der Verarbeitung: kurz „Moment, verarbeite noch …“ zeigen, danach wieder
    /// die Verarbeitungs-Punkte (oder Leerlauf, falls inzwischen fertig).
    private func showBusy() {
        overlay.showMessage(L10n.t(.msgStillProcessing), thenRestore: { [weak self] in
            (self?.tracker.isProcessing ?? false) ? .processing : .idle
        })
    }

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
        modes.reset()
        overlay.setModeLabel(nil)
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

    /// Modus-Text in der Leiste an den aktuellen Modus anpassen.
    private func updateModeLabel() {
        overlay.setModeLabel(ModePrompt.overlayLabel(mode: modes.mode, target: settings.translateTarget))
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
        let mode = modes.mode   // spätere Modifier-Ereignisse ändern dieses Diktat nicht mehr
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
        // Kein Netz: sofort aufbewahren statt bis zum Zeitlimit zu warten (sonst wäre die Taste
        // so lange blockiert und ein nächstes Diktat ginge verloren).
        if !network.isOnline {
            keepForLater(rec.url, mode: mode, message: L10n.t(.msgSavedOffline), reason: "offline")
            return
        }

        tracker.processingStarted()
        overlay.set(.processing)

        let url = rec.url
        transcribeAndClean(fileURL: url, apiKey: key, target: target, mode: mode,
                           duration: rec.duration) { [weak self] result in
            guard let self = self else { try? FileManager.default.removeItem(at: url); return }
            switch result {
            case .success(let text):
                try? FileManager.default.removeItem(at: url)
                if text.isEmpty {
                    self.tracker.processingEnded()
                    self.overlay.showMessage(L10n.t(.msgNothingRecognized))
                    return
                }
                self.deliver(text, to: target)
            case .failure(let e):
                // Vorübergehender Fehler (offline, Groq ausgelastet, Key ungültig): Aufnahme aufbewahren.
                if AppDelegate.isRetryable(e) {
                    self.keepForLater(url, mode: mode, message: AppDelegate.savedMessage(for: e),
                                      reason: AppDelegate.logDescription(e))
                } else {
                    try? FileManager.default.removeItem(at: url)
                    self.fail(e)
                }
            }
        }
    }

    /// Aufnahme für später aufbewahren (im Modus der Aufnahme), Verarbeitung beenden und `message`
    /// zeigen. Geht das Aufbewahren nicht, die Datei löschen und nicht „gespeichert“ melden.
    /// `reason`: nur für das Protokoll (nie Diktat-Inhalte).
    private func keepForLater(_ url: URL, mode: DictationMode, message: String, reason: String) {
        if pending.keep(url, mode: mode) != nil {
            tracker.processingEnded()
            NSLog("Utter: recording kept for later (%@)", reason)
            overlay.showMessage(message)
        } else {
            try? FileManager.default.removeItem(at: url)
            tracker.processingEnded()
            NSLog("Utter error: recording not kept (%@)", reason)
            overlay.showMessage(L10n.t(.msgSaveFailed))
        }
    }

    /// Gemeinsame Verarbeitung für Live-Diktat und gespeicherte Aufnahmen:
    /// transkribieren → filtern (auch „Thank you.“ bei kurzer Aufnahme) → optional aufräumen bzw.
    /// Prompt/Übersetzen (429 → Ausweichmodell, sonst Rohtext). Prompt und Übersetzen nutzen das
    /// Sprachmodell immer, auch wenn „Aufräumen“ aus ist. `duration`: Aufnahmedauer in Sekunden.
    /// Fügt nichts ein und löscht keine Datei. `completion` läuft genau einmal auf dem Main-Thread.
    /// Erfolg mit leerem Text = nichts erkannt. Fehler kommen nur aus der Transkription.
    private func transcribeAndClean(fileURL: URL, apiKey: String, target: PasteTarget,
                                    mode: DictationMode, duration: TimeInterval,
                                    completion: @escaping (Result<String, Error>) -> Void) {
        let vocab = settings.vocabulary
        let lang: String? = settings.language == "auto" ? nil : settings.language
        let prompt: String? = vocab.isEmpty ? nil : String(vocab.joined(separator: ", ").prefix(600))
        let useLLM = settings.cleanupEnabled || mode != .normal
        let llm = settings.cleanupModel
        let translateTarget = settings.translateTarget

        groq.transcribe(fileURL: fileURL, apiKey: apiKey, model: settings.transcriptionModel,
                        language: lang, prompt: prompt) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let e):
                    completion(.failure(e))
                case .success(let raw):
                    var text = TextFilter.clean(raw)
                    // Kurze, fast stille Aufnahme, deren ganzer Text eine Floskel ist → nichts erkannt.
                    if FillerFilter.isHallucination(text, duration: duration) { text = "" }
                    guard !text.isEmpty, useLLM, let self = self else {
                        completion(.success(text)); return
                    }
                    self.cleanupText(text, appName: target.appName, vocab: vocab, mode: mode,
                                     translateTarget: translateTarget, apiKey: apiKey,
                                     model: llm, mayRetry: true, completion: completion)
                }
            }
        }
    }

    /// Aufräumen bzw. Prompt/Übersetzen mit einmaligem Wechsel auf das Ausweichmodell bei 429;
    /// sonst (oder bei unplausibler Antwort) Rohtext zurückgeben.
    private func cleanupText(_ text: String, appName: String?, vocab: [String], mode: DictationMode,
                             translateTarget: TranslateTarget, apiKey: String,
                             model: CleanupModel, mayRetry: Bool,
                             completion: @escaping (Result<String, Error>) -> Void) {
        groq.cleanup(text: text, appName: appName, vocabulary: vocab, mode: mode, target: translateTarget,
                     apiKey: apiKey, model: model.rawValue) { [weak self] r in
            DispatchQueue.main.async {
                switch r {
                case .success(let c):
                    let ok = TextFilter.plausible(cleaned: c, raw: text, mode: mode)
                    if !ok, mode != .normal { self?.pendingNotice = L10n.t(.msgModeFailed) }
                    completion(.success(ok ? c : text))
                case .failure(let e):
                    if mayRetry, let self = self, let g = e as? GroqError, case .http(429, _) = g,
                       let next = ModelPolicy.fallback(afterHTTPStatus: 429, from: model) {
                        self.cleanupText(text, appName: appName, vocab: vocab, mode: mode,
                                         translateTarget: translateTarget, apiKey: apiKey,
                                         model: next, mayRetry: false, completion: completion)
                    } else {
                        // Aufräumen/Modus fehlgeschlagen oder abgeschnitten → Rohtext. Bei Prompt/Übersetzen
                        // Bescheid geben, damit niemand glaubt, der Text sei umgewandelt.
                        NSLog("Utter LLM step failed: %@", AppDelegate.logDescription(e))
                        if mode != .normal {
                            self?.pendingNotice = L10n.t(.msgModeFailed)
                        } else if self?.cleanupFailureShown == false {
                            // Beim normalen Aufräumen einmal pro Sitzung melden (sonst fiele ein
                            // dauerhaftes Problem, z. B. ein abgeschaltetes Modell, nie auf).
                            self?.cleanupFailureShown = true
                            self?.pendingNotice = L10n.t(.msgCleanupFailed)
                        }
                        completion(.success(text))
                    }
                }
            }
        }
    }

    /// - Returns: true, wenn eingefügt wurde (false: App gewechselt, Text unter „Letzten Text kopieren“).
    @discardableResult
    private func deliver(_ text: String, to target: PasteTarget) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        tracker.processingEnded()

        // Inzwischen eine andere App vorne? Dann nicht einfügen; Text bleibt unter „Letzten Text kopieren“.
        let nowPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = target.pid, nowPID == pid else {
            lastText = AppDelegate.withTrailingSpace(trimmed)
            pendingNotice = nil
            overlay.showMessage(L10n.t(.msgNotPastedAppChanged))
            return false
        }

        // In Terminals keine Zeilenumbrüche einfügen (sonst würde sofort ein Befehl ausgeführt).
        let t = AppDelegate.withTrailingSpace(TerminalSafety.sanitize(trimmed, bundleID: target.bundleID))
        lastText = t
        Paster.paste(t)
        overlay.set(.idle)
        if let notice = pendingNotice { overlay.showMessage(notice) }
        pendingNotice = nil
        return true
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

    /// Lohnt sich ein späterer neuer Versuch? (Entscheidung in `RetryPolicy`, Sources/Core.)
    /// `.parse` entsteht nur bei 2xx mit unerwarteter Antwort (z. B. WLAN-Anmeldeseite) → vorübergehend.
    private static func isRetryable(_ e: Error) -> Bool {
        if let g = e as? GroqError {
            switch g {
            case .http(let code, _): return RetryPolicy.isRetryable(httpStatus: code)
            case .parse: return true
            }
        }
        let ns = e as NSError
        return ns.domain == NSURLErrorDomain && RetryPolicy.isRetryable(urlErrorCode: ns.code)
    }

    /// Beim Senden gespeicherter Aufnahmen nach einem vorübergehenden Fehler ganz aufhören?
    /// Ja bei Netzwerkfehlern und HTTP 401/429 (träfen jede weitere Datei genauso); sonst nur
    /// diese Datei überspringen (bleibt gespeichert) und mit der nächsten weitermachen.
    private static func stopsBatch(_ e: Error) -> Bool {
        if let g = e as? GroqError {
            switch g {
            case .http(let code, _): return RetryPolicy.stopsBatch(httpStatus: code)
            case .parse: return false
            }
        }
        return (e as NSError).domain == NSURLErrorDomain
    }

    /// Meldung, wenn eine Aufnahme aufbewahrt wurde.
    private static func savedMessage(for e: Error) -> String {
        if let g = e as? GroqError, case .http(let code, _) = g {
            if code == 401 { return L10n.t(.msgSavedInvalidKey) }
            if (300...399).contains(code) { return L10n.t(.msgSavedOffline) }   // Umleitung ≈ kein Internet
            return L10n.t(.msgSavedBusy)
        }
        return L10n.t(.msgSavedOffline)   // Netzwerkfehler, `.parse` (Anmeldeseite statt Groq)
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
        modes = ModeTracker(hotkey: k)   // Übersetzen-Taste hängt von der Sprechtaste ab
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
        menu.addItem(info(ModePrompt.menuHint(hotkey: settings.hotkey)))
        if settings.apiKey == nil { menu.addItem(info(L10n.t(.menuNoKeyWarning))) }
        if !AXIsProcessTrusted() { menu.addItem(info(L10n.t(.menuNoAccessWarning))) }
        menu.addItem(.separator())

        // Abgelaufene nicht mehr anbieten (App kann tagelang laufen) – aber nie während eines Sendevorgangs.
        if !tracker.isProcessing { pending.removeExpired() }
        let pendingCount = pending.count
        if pendingCount > 0 {
            let busy = tracker.isRecording || tracker.isProcessing
            let send = item(L10n.t(.menuSendPending, String(pendingCount)), #selector(sendPending))
            send.isEnabled = !busy
            menu.addItem(send)
            let del = item(L10n.t(.menuDeletePending), #selector(deletePending))
            del.isEnabled = !busy
            menu.addItem(del)
            menu.addItem(.separator())
        }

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

        let targetItem = NSMenuItem(title: L10n.t(.menuTranslateTarget), action: nil, keyEquivalent: "")
        let targetMenu = NSMenu()
        targetMenu.autoenablesItems = false
        let currentTarget = settings.translateTarget
        for t in TranslateTarget.allCases {
            let i = item(L10n.t(t.l10nKey), #selector(setTranslateTarget(_:)), checked: currentTarget == t)
            i.representedObject = t.rawValue
            targetMenu.addItem(i)
        }
        targetItem.submenu = targetMenu
        targetItem.isEnabled = ModeTracker.translateModifier(for: settings.hotkey) != []
        menu.addItem(targetItem)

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

    // MARK: Gespeicherte Aufnahmen

    /// Sendet alle gespeicherten Aufnahmen (älteste zuerst) durch dieselbe Verarbeitung wie ein Diktat
    /// und fügt die Texte gesammelt in die App ein, die beim Klick vorne war.
    @objc private func sendPending() {
        // Ziel sofort merken. Ein Klick ins Statusmenü aktiviert Utter nicht, vorne ist also die App des Nutzers.
        let front = NSWorkspace.shared.frontmostApplication
        let isSelf = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        // Ist doch Utter vorne (z. B. Einrichtungsfenster), nicht einfügen: deliver() legt den Text dann
        // nur unter „Letzten Text kopieren“ ab.
        let target = PasteTarget(pid: isSelf ? nil : front?.processIdentifier, bundleID: front?.bundleIdentifier,
                                 appName: front?.localizedName)
        guard !tracker.isRecording, !tracker.isProcessing else { return }
        pending.removeExpired()
        let files = pending.files()
        guard !files.isEmpty else { return }
        guard let key = settings.apiKey else {
            overlay.showMessage(L10n.t(.msgNoAPIKey))
            return
        }
        // Kein Netz: gar nicht erst anfangen, Aufnahmen bleiben gespeichert.
        guard network.isOnline else {
            overlay.showMessage(L10n.t(.msgStillOffline))
            return
        }
        tracker.processingStarted()   // blockiert neue Aufnahmen bis zum Ende
        overlay.set(.processing)
        sendPendingFiles(files, index: 0, apiKey: key, target: target, batch: PendingBatch())
    }

    /// Eine Datei nach der anderen. Erfolg → merken (gelöscht wird erst nach dem Einfügen), weiter.
    /// Vorübergehender Fehler → Datei bleibt; bei Netzwerkfehler/401/429 aufhören (Rest bleibt
    /// gespeichert), sonst weiter mit der nächsten. Dauerhafter Fehler → diese Datei löschen, weiter.
    private func sendPendingFiles(_ files: [URL], index: Int, apiKey: String, target: PasteTarget,
                                  batch: PendingBatch) {
        guard index < files.count else {
            finishPendingSend(batch, target: target)
            return
        }
        let url = files[index]
        // Im Modus der Aufnahme senden (steht im Dateinamen; alte Namen → Normal).
        let mode = PendingFiles.mode(fromName: url.lastPathComponent)
        transcribeAndClean(fileURL: url, apiKey: apiKey, target: target, mode: mode,
                           duration: AppDelegate.audioDuration(of: url)) { [weak self] result in
            guard let self = self else { return }
            var next = batch
            switch result {
            case .success(let text):
                next.done.append(url)
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { next.texts.append(trimmed) }
            case .failure(let e):
                NSLog("Utter error (saved recording): %@", AppDelegate.logDescription(e))
                if AppDelegate.isRetryable(e) {
                    next.keptError = e
                    if AppDelegate.stopsBatch(e) {
                        self.finishPendingSend(next, target: target)
                        return
                    }
                } else {
                    try? FileManager.default.removeItem(at: url)
                    next.discardedError = e
                }
            }
            self.sendPendingFiles(files, index: index + 1, apiKey: apiKey, target: target, batch: next)
        }
    }

    /// Dauer einer gespeicherten WAV-Datei in Sekunden. Unbekannt → `FillerFilter.maxDuration`,
    /// damit der Floskel-Filter dann nichts verwirft.
    private static func audioDuration(of url: URL) -> TimeInterval {
        guard let f = try? AVAudioFile(forReading: url) else { return FillerFilter.maxDuration }
        let rate = f.fileFormat.sampleRate
        guard rate > 0 else { return FillerFilter.maxDuration }
        return Double(f.length) / rate
    }

    /// Alle erkannten Texte einmal gemeinsam einfügen (ein einziger Einfügevorgang, keine
    /// Zwischenablage-Konflikte). Terminals: mit Leerzeichen getrennt, sonst mit Leerzeile.
    /// Erst danach die verarbeiteten Dateien löschen: `deliver()` legt den Text in jedem Fall
    /// unter „Letzten Text kopieren“ ab (eingefügt oder App gewechselt).
    private func finishPendingSend(_ batch: PendingBatch, target: PasteTarget) {
        guard !batch.texts.isEmpty else {
            pending.remove(batch.done)   // nichts erkannt – nichts zu verlieren
            if let e = batch.keptError {
                tracker.processingEnded()
                overlay.showMessage(AppDelegate.savedMessage(for: e))
            } else if let e = batch.discardedError {
                fail(e)   // beendet die Verarbeitung und zeigt den Fehler
            } else {
                tracker.processingEnded()
                overlay.showMessage(L10n.t(.msgNothingRecognized))
            }
            return
        }
        let separator = TerminalSafety.isTerminal(target.bundleID) ? " " : "\n\n"
        // Hinweis aus dem KI-Schritt hier selbst zeigen, damit „noch gespeichert“ ihn nicht überdeckt.
        let notice = pendingNotice
        pendingNotice = nil
        let pasted = deliver(batch.texts.joined(separator: separator), to: target)
        // Nur löschen, wenn wirklich eingefügt wurde. Bei „App gewechselt“ bleiben die Aufnahmen
        // gespeichert (lieber später doppelt als verloren); der Text liegt zusätzlich im Menü.
        if pasted { pending.remove(batch.done) }
        // Rest noch gespeichert: darauf hinweisen (außer „App gewechselt“ steht schon da).
        if pasted, let n = notice {
            overlay.showMessage(n)
        } else if pasted, batch.keptError != nil {
            overlay.showMessage(L10n.t(.msgSomeStillSaved))
        }
    }

    @objc private func deletePending() {
        guard !tracker.isRecording, !tracker.isProcessing else { return }
        // Nur löschen, was beim Öffnen des Dialogs da war (nicht später hinzugekommene Aufnahmen).
        let files = pending.files()
        guard !files.isEmpty else { return }
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)   // sonst erscheint der Dialog hinter anderen Fenstern
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t(.alertDeletePendingTitle)
        alert.informativeText = L10n.t(.alertDeletePendingText)
        alert.addButton(withTitle: L10n.t(.alertDelete))
        alert.addButton(withTitle: L10n.t(.alertCancel))
        let response = alert.runModal()
        _ = previous?.activate(options: [])   // Fokus an die vorherige App zurückgeben
        guard response == .alertFirstButtonReturn else { return }
        // Während der Dialog offen war, könnte ein Senden begonnen haben.
        guard !tracker.isProcessing else { return }
        pending.remove(files)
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
    @objc private func setTranslateTarget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = TranslateTarget(rawValue: raw) else { return }
        settings.translateTarget = t
        if tracker.isRecording { updateModeLabel() }   // „→ EN“ sofort anpassen
    }
    @objc private func openDictionary() { NSWorkspace.shared.open(settings.dictionaryURL) }
    @objc private func copyLastText() {
        guard let t = lastText else { return }
        // Nur auf diesem Mac (nicht über die universelle Zwischenablage teilen).
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(t, forType: .string)
    }
    /// Öffnet die Bedienungshilfen-Einstellungen direkt – ohne zusätzliches System-Dialogfenster,
    /// das sonst neben den Einstellungen offen bleibt. Nur beim allerersten Klick (auch über
    /// Neustarts hinweg, gemerkt in UserDefaults) trägt `checkAccessibility(prompt: true)` Utter in
    /// die Liste ein (macOS zeigt dann seinen eigenen Dialog, dessen Knopf zu den Einstellungen führt).
    /// Jeder weitere Klick – oder wenn der Zugriff schon da ist – öffnet die Einstellungen.
    @objc private func openAccessibility() {
        let defaults = UserDefaults.standard
        if AXIsProcessTrusted() || defaults.bool(forKey: AppDelegate.axPromptedKey) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        } else {
            defaults.set(true, forKey: AppDelegate.axPromptedKey)
            checkAccessibility(prompt: true)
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
