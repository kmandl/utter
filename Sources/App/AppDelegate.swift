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
    /// Classifies reports from `network` (the first report after launch is not "back online").
    private var connectivity = ConnectivityTracker()
    private lazy var keys = HotkeyMonitor(hotkey: settings.hotkey)
    /// Swallows Esc while recording.
    private let escapeTap = EscapeTap()
    /// Time (`now()`) of the last wake from sleep; nil = none since launch.
    private var lastWake: TimeInterval?
    private var overlay: Overlay!
    private var statusItem: NSStatusItem!

    private let tracker = PressTracker()
    /// Output mode (Normal / Prompt / Translate) of the current recording; recreated when the key changes.
    private var modes = ModeTracker(hotkey: Settings.shared.hotkey)
    /// Notice to show after the next paste (e.g. mode failed -> raw text).
    private var pendingNotice: String?
    private var cleanupFailureShown = false
    private var revealed = false
    private var revealWork: DispatchWorkItem?
    private var lastText: String?
    /// Saved recordings whose text is in `lastText` but which were kept (copied, app
    /// switched, or pasted without a confirmed field). "Copy last text" deletes them: you have
    /// explicitly taken the text, so sending again would paste it twice.
    private var lastTextFiles: [URL] = []
    /// "Saved recordings" -> send is currently running.
    private var sendingBatch = false
    /// Esc while sending: stop after the current file (the rest stays saved).
    private var batchStopRequested = false
    /// Progress while sending several recordings ("Sending 2/5 ..."); nil = none.
    private var batchProgress: String?
    private var trustTimer: Timer?
    private var onboarding: OnboardingWindowController?
    /// UserDefaults key: the system dialog for Accessibility has already been requested once.
    private static let axPromptedKey = "axPrompted"
    /// Ends a recording automatically after `PressTracker.maxRecordingDuration`.
    private var maxDurationTimer: Timer?
    /// Live recording currently being transcribed - kept on quit instead of being deleted.
    private var inFlight: (url: URL, mode: DictationMode)?
    /// Shorter or quieter recordings are considered accidental ("nothing heard") and are discarded.
    private static let minDuration: TimeInterval = 0.35
    private static let minPeak: Float = 0.1

    /// Result of `deliver(_:to:savedBatch:)`.
    private enum Delivery: Equatable {
        /// Sent ⌘V (or inserted directly). `confirmed`: the field was confirmed editable - only then
        /// are sent recordings deleted. `clipboardReplaced`: a very large clipboard was replaced.
        case pasted(confirmed: Bool, clipboardReplaced: Bool)
        /// Only placed on the clipboard ("Copied - press ⌘V"), nothing pasted (password field).
        case copied
        /// Another app is in front: nothing pasted, text available under "Copy last text".
        case appChanged
    }

    /// Where the dictation belongs: the app that was in front when the recording ended.
    private struct PasteTarget {
        let pid: pid_t?
        /// Local only (e.g. terminal detection) - never sent to Groq.
        let bundleID: String?
    }

    /// Intermediate state while sending saved recordings.
    private struct PendingBatch {
        /// Recognized texts, in order.
        var texts: [String] = []
        /// Successfully processed files - delete only after `deliver()` (otherwise data loss on a crash).
        var done: [URL] = []
        /// Last transient error: at least one recording stays saved.
        var keptError: Error?
        /// Last permanent error: this recording was deleted.
        var discardedError: Error?
        /// Stopped with Esc: the recordings not yet sent stay saved.
        var stopped = false
    }

    // MARK: Start

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.lang = Lang.detect(Locale.preferredLanguages)
        rescueLeftoverRecordings()       // Recordings left behind by a crash or similar
        pending.removeExpired()          // kept recordings older than 3 days
        pending.removeConversionLeftovers()   // leftovers of an aborted AAC conversion
        pending.excludeExistingFromBackup()   // stop backing up folders from older versions via Time Machine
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
            // No recording starts during processing (PressTracker reports .none) - give notice.
            let busy = self.tracker.isProcessing
            self.handle(self.tracker.press(at: AppDelegate.now()))
            if busy { self.showBusy() }
        }
        keys.onRelease = { [weak self] in self?.handle(self?.tracker.release(at: AppDelegate.now()) ?? .none) }
        keys.onKeyDown = { [weak self] code in
            guard let self = self else { return }
            self.modes.keyPressed()   // held ⇧/⌥ + key (e.g. capital letter) is not a mode tap
            if code == 53, self.sendingBatch {
                self.requestBatchStop()
                return
            }
            self.handle(self.tracker.otherKey(code, keyHeld: self.keys.isDown))
        }
        // Esc during recording: swallowed (does not reach the front app) and handled here.
        // (While sending, the tap is off; Esc then arrives via `keys.onKeyDown`.)
        escapeTap.onEscape = { [weak self] in
            guard let self = self else { return }
            if self.sendingBatch {
                self.requestBatchStop()
            } else {
                self.handle(self.tracker.otherKey(53, keyHeld: self.keys.isDown))
            }
        }
        // Pass on every modifier change, even without a recording (otherwise a previously held ⇧ would count).
        keys.onModifiers = { [weak self] mods in
            guard let self = self else { return }
            if self.modes.modifiersChanged(mods, recording: self.tracker.isRecording) != nil {
                self.updateModeLabel()
            }
        }
        keys.start()

        // Show online/offline; saved recordings are never sent automatically.
        network.onChange = { [weak self] online in self?.networkChanged(online: online) }
        network.start()
        // After waking, Wi-Fi reconnects - no "back online" shortly afterwards.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.lastWake = AppDelegate.now()
        }

        // The setup assistant asks for permissions one by one; here only a silent check.
        checkAccessibility(prompt: false)

        if !settings.onboardingDone || settings.apiKey == nil || !AXIsProcessTrusted() {
            DispatchQueue.main.async { [weak self] in self?.showSetup() }
        }
    }

    /// Connection changed (main thread): "Offline" in the bar or next to the waveform,
    /// on reconnect briefly "Back online" (with the number of saved recordings).
    /// At launch (first report) no "back online", but still the notice about saved recordings as before.
    private func networkChanged(online: Bool) {
        let event = connectivity.update(online, now: AppDelegate.now())
        overlay.setIdleStatus(OnlineStatus.idleLabel(online: online))
        if tracker.isRecording { updateModeLabel() }
        // No message during recording/processing (it would displace the waveform or dots).
        let busy = tracker.isRecording || tracker.isProcessing
        switch event {
        case .initial(let isOnline):
            if isOnline, !busy, pending.count > 0 { overlay.showMessage(L10n.t(.msgPendingReady)) }
        case .backOnline(let offlineFor):
            // Only after a real interruption (rules in `OnlineStatus.announcesBackOnline`: >= 2 s "offline" and
            // recordings saved or >= 10 s; not right after waking) and without displacing a currently visible
            // message; the bar then simply stops showing "Offline".
            let count = pending.count
            let sinceWake = lastWake.map { AppDelegate.now() - $0 }
            guard !busy, !overlay.isShowingMessage,
                  OnlineStatus.announcesBackOnline(offlineFor: offlineFor, pendingCount: count,
                                                   sinceWake: sinceWake) else {
                return
            }
            overlay.showMessage(OnlineStatus.backOnlineMessage(pendingCount: count), duration: 3)
        case .wentOffline, .unchanged:
            break
        }
    }

    /// Quit (also restart, log out, update): a recording that is being processed or still running
    /// is kept as WAV (synchronously, without AAC conversion so that quitting does not hang) instead of
    /// being deleted with the other temporary files.
    func applicationWillTerminate(_ notification: Notification) {
        network.stop()
        maxDurationTimer?.invalidate()
        if let f = inFlight {
            inFlight = nil
            if FileManager.default.fileExists(atPath: f.url.path) {
                if pending.keep(f.url, mode: f.mode, compress: false) != nil {
                    NSLog("Utter: recording kept on quit (processing)")
                }
            }
        }
        if tracker.isRecording, let rec = recorder.stop() {
            if rec.duration >= AppDelegate.minDuration && rec.peak >= AppDelegate.minPeak {
                if pending.keep(rec.url, mode: modes.mode, compress: false) != nil {
                    NSLog("Utter: recording kept on quit (recording)")
                }
            } else {
                OwnFiles.remove(rec.url)   // too short/silent: deliberately discard as in normal operation
            }
        }
        recorder.cancel()
        rescueLeftoverRecordings()
        Paster.flushPendingRestore()   // do not lose the user's clipboard
    }

    /// Does the file probably contain sound? According to the header >= `minDuration` - or, if the header was
    /// never finished after a crash (length 0/unreadable), large enough for >= `minDuration` of audio
    /// (16 kHz, 16 bit, mono = 32,000 bytes/s, plus up to 4 KB header). When in doubt, keep it.
    private static func mayContainSpeech(_ url: URL) -> Bool {
        if let d = Recorder.fileDuration(url), d >= minDuration { return true }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        return size > 4096 + Int(minDuration * 32_000)
    }

    /// Recordings left over in the temporary folder (crash, saving failed, still in progress on quit):
    /// never simply delete. If one contains sound (>= `minDuration`), it goes to the saved
    /// recordings (menu "Saved recordings" -> send, at most 3 days). Only files without sound (per
    /// `mayContainSpeech`) are deleted. The recording currently running is never touched.
    private func rescueLeftoverRecordings() {
        let active = recorder.currentFileURL?.lastPathComponent
        for url in Recorder.leftoverFiles() where url.lastPathComponent != active {
            if AppDelegate.mayContainSpeech(url) {
                if url.pathExtension == "wav", pending.keep(url, mode: .normal, compress: false) != nil {
                    NSLog("Utter: leftover recording kept for later")
                }
                // Utter no longer creates .m4a in the temporary folder - do not delete readable ones.
            } else {
                OwnFiles.remove(url)
            }
        }
    }

    /// Without an Edit menu, ⌘V does not work in text fields (text fields in the setup assistant).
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

    // MARK: Key logic
    // hold fn -> speak -> release = paste
    // tap fn twice = hands-free recording, tap fn once (or click the bar) = done, Esc = cancel

    // PressTracker (Sources/Core) makes the decisions; here the action is only carried out.
    // Hands-free (double tap/click): PressTracker reports .start(handsFree: true), the app shows
    // the bar immediately. When held, the app schedules revealDue(at:) after tapThreshold.

    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pillClicked() {
        let busy = tracker.isProcessing
        handle(tracker.click())
        if busy { showBusy() }
    }

    /// Key/click during processing: briefly show "Hold on, still processing ...", then back to
    /// the processing dots or the send progress (or idle if it has finished in the meantime).
    private func showBusy() {
        overlay.showMessage(L10n.t(.msgStillProcessing), thenRestore: { [weak self] in
            guard let self = self, self.tracker.isProcessing else { return .idle }
            return self.processingState
        })
    }

    /// Display during processing: dots, when sending several recordings with "Sending 2/5 ...".
    private var processingState: OverlayState {
        if let p = batchProgress { return .progress(p) }
        return .processing
    }

    /// Enable the Esc tap only during recording. When sending saved recordings, Esc is not
    /// swallowed (that can take minutes); it stops sending via the normal key monitor.
    private func syncEscapeTap() {
        escapeTap.setActive(tracker.isRecording)
    }

    /// Esc during "Saved recordings" -> send: stop after the current file, the rest stays saved.
    private func requestBatchStop() {
        guard sendingBatch, !batchStopRequested else { return }
        batchStopRequested = true
        NSLog("Utter: sending saved recordings stopped by Esc")
    }

    private func handle(_ action: PressAction) {
        // First: tap already off before slow work (keychain, AAC conversion) runs -
        // otherwise all key presses on the Mac wait for the main thread.
        syncEscapeTap()
        switch action {
        case .none: break
        case .start(let handsFree): startRecording(handsFree: handsFree)
        case .reveal: reveal()
        case .finish: finishRecording()
        case .cancel(let audible): cancelRecording(audible: audible)
        }
        syncEscapeTap()
    }

    private func reveal() {
        revealed = true
        overlay.set(.recording)
        play("Tink")
    }

    // MARK: Recording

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
        updateModeLabel()   // normal mode: no mode text, offline only "Offline"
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

    /// Adjust the text next to the waveform to the mode and connection (e.g. "Prompt · Offline").
    private func updateModeLabel() {
        let mode = ModePrompt.overlayLabel(mode: modes.mode, target: settings.translateTarget)
        overlay.setModeLabel(OnlineStatus.recordingLabel(mode: mode, online: network.isOnline))
    }

    /// After `PressTracker.maxRecordingDuration`, end the recording normally (process and paste).
    private func startMaxDurationTimer() {
        maxDurationTimer?.invalidate()
        let t = Timer(timeInterval: PressTracker.maxRecordingDuration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.maxDurationTimer = nil
            self.handle(self.tracker.timeLimitReached())
        }
        RunLoop.main.add(t, forMode: .common)   // also runs while a menu is open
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
        // Remember the target app immediately - before anything (e.g. a keychain dialog) can change focus.
        let front = NSWorkspace.shared.frontmostApplication
        let target = PasteTarget(pid: front?.processIdentifier, bundleID: front?.bundleIdentifier)
        let mode = modes.mode   // later modifier events no longer change this dictation
        revealWork?.cancel()
        stopMaxDurationTimer()
        revealed = false
        guard let rec = recorder.stop() else {
            overlay.set(.idle); return
        }
        play("Pop")

        if rec.duration < AppDelegate.minDuration || rec.peak < AppDelegate.minPeak {
            OwnFiles.remove(rec.url)
            if rec.duration >= AppDelegate.minDuration {
                overlay.showMessage(L10n.t(.msgNothingHeard))
            } else {
                overlay.set(.idle)
            }
            return
        }
        // No key readable (never entered or keychain locked/denied): keep, do not delete.
        guard let key = settings.apiKey else {
            keepForLater(rec.url, mode: mode, message: L10n.t(.msgSavedNoKey), reason: "no API key")
            return
        }
        // No network: keep immediately instead of waiting for the timeout (otherwise the key would
        // be blocked for that long and a next dictation would be lost).
        if !network.isOnline {
            keepForLater(rec.url, mode: mode, message: L10n.t(.msgSavedOffline), reason: "offline")
            return
        }

        tracker.processingStarted()
        overlay.set(.processing)

        let url = rec.url
        inFlight = (url, mode)
        transcribeAndClean(fileURL: url, apiKey: key, target: target, mode: mode,
                           duration: rec.duration, peak: rec.peak) { [weak self] result in
            guard let self = self else { OwnFiles.remove(url); return }
            self.inFlight = nil
            switch result {
            case .success(let text):
                OwnFiles.remove(url)
                if text.isEmpty {
                    self.tracker.processingEnded()
                    self.overlay.showMessage(L10n.t(.msgNothingRecognized))
                    return
                }
                // Live: audio is already deleted - the text stays pasted or on the clipboard
                // and under "Copy last text".
                self.deliver(text, to: target, savedBatch: false)
            case .failure(let e):
                // Every error keeps the recording (offline, Groq/account error, model disabled,
                // too long ...) - unless the file itself is unreadable or empty.
                let failure = AppDelegate.failure(e)
                if RetryPolicy.keepsLiveRecording(failure) {
                    self.keepForLater(url, mode: mode, message: FailureMessages.saved(failure),
                                      reason: AppDelegate.logDescription(e))
                } else {
                    OwnFiles.remove(url)
                    self.fail(e)
                }
            }
        }
    }

    /// Keep the recording for later (in the recording's mode), end processing and show `message`.
    /// If keeping fails (disk full, permissions), leave the file in place - never delete -
    /// and do not report "saved".
    /// `reason`: for the log only (never dictation content).
    private func keepForLater(_ url: URL, mode: DictationMode, message: String, reason: String) {
        if pending.keep(url, mode: mode) != nil {
            tracker.processingEnded()
            NSLog("Utter: recording kept for later (%@)", reason)
            overlay.showMessage(message)
        } else {
            tracker.processingEnded()
            NSLog("Utter error: recording not kept (%@), left at %@", reason, url.lastPathComponent)
            overlay.showMessage(L10n.t(.msgSaveFailed))
        }
    }

    /// Shared processing for live dictation and saved recordings:
    /// transcribe -> filter (also "Thank you." for a short, quiet recording) -> optionally clean up or
    /// Prompt/Translate (429 -> fallback model, otherwise raw text). Prompt and Translate always use the
    /// language model, even when "Clean up" is off. `duration`: recording duration in seconds;
    /// `peak`: highest level of the recording (0...1), nil = unknown (saved recordings).
    /// Inserts nothing and deletes no file. `completion` runs exactly once on the main thread.
    /// Success with empty text = nothing recognized. Errors come only from transcription.
    private func transcribeAndClean(fileURL: URL, apiKey: String, target: PasteTarget,
                                    mode: DictationMode, duration: TimeInterval, peak: Float?,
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
                case .success(let transcript):
                    var text = TextFilter.clean(transcript.text)
                    // A short recording whose entire text is a filler phrase, AND quiet or, per Whisper, probably
                    // no speech -> nothing recognized. A clearly spoken "Okay." stays.
                    if FillerFilter.isHallucination(text, duration: duration, peak: peak,
                                                    noSpeechProb: transcript.noSpeechProb) {
                        text = ""
                    }
                    guard !text.isEmpty, useLLM, let self = self else {
                        completion(.success(text)); return
                    }
                    self.cleanupText(text, vocab: vocab, mode: mode,
                                     translateTarget: translateTarget, apiKey: apiKey,
                                     model: llm, mayRetry: true, completion: completion)
                }
            }
        }
    }

    /// Clean up or Prompt/Translate with a one-time switch to the fallback model on 429;
    /// otherwise (or on an implausible response) return the raw text.
    private func cleanupText(_ text: String, vocab: [String], mode: DictationMode,
                             translateTarget: TranslateTarget, apiKey: String,
                             model: CleanupModel, mayRetry: Bool,
                             completion: @escaping (Result<String, Error>) -> Void) {
        groq.cleanup(text: text, vocabulary: vocab, mode: mode, target: translateTarget,
                     apiKey: apiKey, model: model.rawValue) { [weak self] r in
            DispatchQueue.main.async {
                switch r {
                case .success(let c):
                    let ok = TextFilter.plausible(cleaned: c, raw: text, mode: mode, vocabulary: vocab)
                    // Never log dictation content - only that the check kicked in.
                    if !ok { NSLog("Utter: LLM result rejected by plausibility check, using raw text (%@)", mode.rawValue) }
                    if !ok, mode != .normal { self?.pendingNotice = L10n.t(.msgModeFailed) }
                    completion(.success(ok ? c : text))
                case .failure(let e):
                    if mayRetry, let self = self, let g = e as? GroqError, case .http(429, _) = g,
                       let next = ModelPolicy.fallback(afterHTTPStatus: 429, from: model) {
                        self.cleanupText(text, vocab: vocab, mode: mode,
                                         translateTarget: translateTarget, apiKey: apiKey,
                                         model: next, mayRetry: false, completion: completion)
                    } else {
                        // Clean-up/mode failed or truncated -> raw text. For Prompt/Translate,
                        // give notice so nobody believes the text was transformed.
                        NSLog("Utter LLM step failed: %@", AppDelegate.logDescription(e))
                        if mode != .normal {
                            self?.pendingNotice = L10n.t(.msgModeFailed)
                        } else if self?.cleanupFailureShown == false {
                            // For normal clean-up, report once per session (otherwise a
                            // persistent problem, e.g. a disabled model, would never be noticed).
                            self?.cleanupFailureShown = true
                            self?.pendingNotice = L10n.t(.msgCleanupFailed)
                        }
                        completion(.success(text))
                    }
                }
            }
        }
    }

    /// Insert text (rules in `DeliveryPolicy`, check via `Paster.focusCheck`):
    /// - Live (`savedBatch: false`): always insert - except into a detected password field or without
    ///   Accessibility access; then only copy ("Copied - press ⌘V"). Electron/web apps often do not
    ///   report their fields as editable, so "unknown" is not a reason.
    /// - Saved recordings (`savedBatch: true`): insert likewise; `.pasted(confirmed:)` says whether the
    ///   field was confirmed editable (only then does the caller delete the files). Notices are then shown
    ///   by the caller (`finishPendingSend`); live, this function shows them.
    @discardableResult
    private func deliver(_ text: String, to target: PasteTarget, savedBatch: Bool) -> Delivery {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        tracker.processingEnded()

        // Another app in front in the meantime? Then do not insert; text stays under "Copy last text".
        // Checked here and again right before inserting (the Accessibility query can take a while).
        func targetStillInFront() -> Bool {
            guard let pid = target.pid else { return false }
            return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }
        func appChanged() -> Delivery {
            lastText = AppDelegate.withTrailingSpace(trimmed)
            lastTextFiles = []
            pendingNotice = nil
            overlay.showMessage(L10n.t(.msgNotPastedAppChanged))
            return .appChanged
        }
        guard targetStillInFront() else { return appChanged() }

        // Do not insert line breaks in terminals (otherwise a command would run immediately).
        let t = AppDelegate.withTrailingSpace(TerminalSafety.sanitize(trimmed, bundleID: target.bundleID))
        lastText = t
        lastTextFiles = []

        let check = Paster.focusCheck()
        let paste: Bool
        let confirmed: Bool
        if savedBatch {
            let decision = DeliveryPolicy.savedBatch(check)
            paste = decision != .copyAndKeep
            confirmed = decision == .pasteAndRemove
        } else {
            paste = DeliveryPolicy.pastesLive(check)
            confirmed = check == .editable
        }
        guard paste else {
            NSLog("Utter: not pasted (%@), text copied", String(describing: check))
            Paster.copy(t)
            pendingNotice = nil
            overlay.showMessage(L10n.t(.msgCopiedPressPaste))
            return .copied
        }
        guard targetStillInFront() else { return appChanged() }
        let replaced = Paster.paste(t, keepOnClipboard: settings.keepTextOnClipboard) == .clipboardReplaced
        overlay.set(.idle)
        if !savedBatch {
            // "Clipboard replaced" takes precedence over the AI notice (only one message is visible).
            if replaced {
                overlay.showMessage(L10n.t(.msgClipboardReplaced))
            } else if let notice = pendingNotice {
                overlay.showMessage(notice)
            }
            pendingNotice = nil
        }
        return .pasted(confirmed: confirmed, clipboardReplaced: replaced)
    }

    /// Append a space after a sentence end so that the next dictation connects cleanly.
    private static func withTrailingSpace(_ text: String) -> String {
        if let last = text.last, ".!?:".contains(last) { return text + " " }
        return text
    }

    /// Log only the status code or error domain/code, never response texts (may contain dictation).
    private static func logDescription(_ e: Error) -> String {
        if let g = e as? GroqError {
            switch g {
            case .http(let code, _): return "HTTP \(code)"
            case .parse: return "parse"
            case .unreadableFile: return "unreadable file"
            }
        }
        let ns = e as NSError
        return "\(ns.domain) \(ns.code)"
    }

    /// Map the error for `RetryPolicy` / `FailureMessages` (Sources/Core).
    /// `.parse` arises only for 2xx with an unexpected response (e.g. Wi-Fi login page).
    private static func failure(_ e: Error) -> TranscriptionFailure {
        if let g = e as? GroqError {
            switch g {
            case .http(let code, let message): return .http(status: code, message: message)
            case .parse: return .parse
            case .unreadableFile: return .unreadableFile
            }
        }
        let ns = e as NSError
        return ns.domain == NSURLErrorDomain ? .url(code: ns.code) : .other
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

    // MARK: Choose key

    /// All texts for key selection in one place.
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

    /// Common path for the menu and the setup assistant.
    private func applyHotkey(_ k: Hotkey) {
        guard k != settings.hotkey else { return }
        // Silently discard a running recording, reset state, start the monitor with the new key.
        // If a transcription is running, reset nothing (otherwise it overlaps with a new recording).
        if !tracker.isProcessing {
            if tracker.isRecording { cancelRecording(audible: false) }
            tracker.reset()
        }
        settings.hotkey = k
        modes = ModeTracker(hotkey: k)   // the Translate key depends on the speak key
        keys.hotkey = k   // restarts the monitor
        syncEscapeTap()
    }

    // MARK: Menu bar

    private func updateStatusIcon() {
        let ok = settings.apiKey != nil && AXIsProcessTrusted()
        if ok {
            statusItem.button?.image = StatusIcon.arcs()
        } else {
            // Setup incomplete (key or Accessibility missing): show a warning instead of the logo.
            let img = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Utter")
            img?.isTemplate = true
            statusItem.button?.image = img
        }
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

        // Do not offer expired ones any more (the app can run for days) - but never during a send.
        if !tracker.isProcessing { pending.removeExpired() }
        let saved = pending.files()
        if !saved.isEmpty {
            let busy = tracker.isRecording || tracker.isProcessing
            let parent = NSMenuItem(title: L10n.t(.menuSavedRecordings, String(saved.count)), action: nil,
                                    keyEquivalent: "")
            let sub = NSMenu()
            sub.autoenablesItems = false
            // Each recording individually (newest first): click sends only this one; with ⌥ it becomes "Delete: ...".
            let now = Date()
            for url in saved.reversed().prefix(PendingLabel.maxListed) {
                let name = url.lastPathComponent
                let label = PendingLabel.text(date: PendingFiles.date(fromName: name) ?? now,
                                              duration: Recorder.fileDuration(url),
                                              mode: PendingFiles.mode(fromName: name), now: now)
                let send = item(label, #selector(sendOnePending(_:)))
                send.representedObject = url
                send.keyEquivalentModifierMask = []
                send.isEnabled = !busy
                sub.addItem(send)
                let del = item(L10n.t(.menuDeleteOne, label), #selector(deleteOnePending(_:)))
                del.representedObject = url
                del.keyEquivalentModifierMask = [.option]
                del.isAlternate = true
                del.isEnabled = !busy
                sub.addItem(del)
            }
            if saved.count > PendingLabel.maxListed {
                sub.addItem(info(L10n.t(.menuMoreSaved, String(saved.count - PendingLabel.maxListed))))
            }
            sub.addItem(.separator())
            let sendAll = item(L10n.t(.menuSendPending, String(saved.count)), #selector(sendPending))
            sendAll.isEnabled = !busy
            sub.addItem(sendAll)
            let delAll = item(L10n.t(.menuDeletePending), #selector(deletePending))
            delAll.isEnabled = !busy
            sub.addItem(delAll)
            parent.submenu = sub
            menu.addItem(parent)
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

        // On/off settings stay open when clicked, so several can be switched in a row.
        menu.addItem(ToggleMenuItem.make(title: L10n.t(.menuSounds), isOn: settings.soundsEnabled) { [weak self] on in
            self?.settings.soundsEnabled = on
        })
        menu.addItem(ToggleMenuItem.make(title: L10n.t(.menuAlwaysShowBar), isOn: settings.alwaysShowBar) { [weak self] on in
            guard let self = self else { return }
            self.settings.alwaysShowBar = on
            self.overlay.setShowIdle(on)
        })
        menu.addItem(ToggleMenuItem.make(title: L10n.t(.menuKeepOnClipboard),
                                         isOn: settings.keepTextOnClipboard) { [weak self] on in
            self?.settings.keepTextOnClipboard = on
        })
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

    // MARK: Saved recordings

    /// Sends all saved recordings (oldest first) through the same processing as a dictation
    /// and inserts the texts together into the app that was in front at the click.
    @objc private func sendPending() {
        let target = menuClickTarget()
        guard !tracker.isRecording, !tracker.isProcessing else { return }
        pending.removeExpired()
        startSending(pending.files(), target: target)
    }

    /// Sends only the clicked saved recording. The others stay (until you send them,
    /// delete them, or they expire after 3 days). Here too, deletion happens only after confirmed insertion.
    @objc private func sendOnePending(_ sender: NSMenuItem) {
        let target = menuClickTarget()
        guard !tracker.isRecording, !tracker.isProcessing,
              let url = sender.representedObject as? URL else { return }
        pending.removeExpired()   // the menu may have been open for a long time
        guard pending.files().contains(url) else { return }
        startSending([url], target: target)
    }

    /// Deletes only the clicked saved recording (menu item with the ⌥ key held).
    @objc private func deleteOnePending(_ sender: NSMenuItem) {
        guard !tracker.isRecording, !tracker.isProcessing,
              let url = sender.representedObject as? URL,
              pending.files().contains(url) else { return }
        pending.remove([url])
        lastTextFiles.removeAll { $0 == url }
    }

    /// Remember the target at the menu click. A click in the status menu does not activate Utter, so the front is
    /// the user's app. If Utter is in front after all (e.g. setup window), do not insert: deliver() then only
    /// stores the text under "Copy last text".
    private func menuClickTarget() -> PasteTarget {
        let front = NSWorkspace.shared.frontmostApplication
        let isSelf = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        return PasteTarget(pid: isSelf ? nil : front?.processIdentifier, bundleID: front?.bundleIdentifier)
    }

    private func startSending(_ files: [URL], target: PasteTarget) {
        guard !files.isEmpty else { return }
        guard let key = settings.apiKey else {
            overlay.showMessage(L10n.t(.msgNoAPIKey))
            return
        }
        // No network: do not even start, recordings stay saved.
        guard network.isOnline else {
            overlay.showMessage(L10n.t(.msgStillOffline))
            return
        }
        tracker.processingStarted()   // blocks new recordings until the end
        sendingBatch = true
        batchStopRequested = false
        batchProgress = nil
        syncEscapeTap()   // Sending: tap off; Esc stops via the key monitor (it is not swallowed)
        overlay.set(.processing)
        sendPendingFiles(files, index: 0, apiKey: key, target: target, batch: PendingBatch())
    }

    /// One file after another. Success -> remember (deleted only after insertion), continue.
    /// Error -> `RetryPolicy.batchAction`: keep the file and stop (rest stays saved), keep
    /// and continue (e.g. timeout), or - only for an unreadable/empty file - delete and continue.
    /// Esc (`batchStopRequested`) stops after the current file; the others stay saved.
    /// With several files, the bar shows progress ("Sending 2/5 ...").
    private func sendPendingFiles(_ files: [URL], index: Int, apiKey: String, target: PasteTarget,
                                  batch: PendingBatch) {
        guard index < files.count else {
            finishPendingSend(batch, target: target)
            return
        }
        if batchStopRequested {
            var stopped = batch
            stopped.stopped = true
            finishPendingSend(stopped, target: target)
            return
        }
        if files.count > 1 {
            batchProgress = L10n.t(.msgSendingProgress, String(index + 1), String(files.count))
            overlay.set(processingState)
        }
        let url = files[index]
        // Send in the recording's mode (stored in the file name; old names -> Normal).
        let mode = PendingFiles.mode(fromName: url.lastPathComponent)
        transcribeAndClean(fileURL: url, apiKey: apiKey, target: target, mode: mode,
                           duration: AppDelegate.audioDuration(of: url), peak: nil) { [weak self] result in
            guard let self = self else { return }
            var next = batch
            switch result {
            case .success(let text):
                next.done.append(url)
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { next.texts.append(trimmed) }
            case .failure(let e):
                NSLog("Utter error (saved recording): %@", AppDelegate.logDescription(e))
                switch RetryPolicy.batchAction(AppDelegate.failure(e)) {
                case .keepAndStop:
                    // Every further file would be hit the same way (key, account, network, limit ...): all others stay.
                    next.keptError = e
                    self.finishPendingSend(next, target: target)
                    return
                case .keepAndSkip:
                    next.keptError = e
                case .discardFile:
                    // Only an unreadable/empty file is deleted.
                    OwnFiles.remove(url)
                    next.discardedError = e
                }
            }
            self.sendPendingFiles(files, index: index + 1, apiKey: apiKey, target: target, batch: next)
        }
    }

    /// Duration of a saved recording (WAV or AAC/.m4a, `AVAudioFile` reads both) in seconds.
    /// Unknown -> `FillerFilter.maxDuration`, so that the filler filter then discards nothing.
    private static func audioDuration(of url: URL) -> TimeInterval {
        guard let f = try? AVAudioFile(forReading: url) else { return FillerFilter.maxDuration }
        let rate = f.fileFormat.sampleRate
        guard rate > 0 else { return FillerFilter.maxDuration }
        return Double(f.length) / rate
    }

    /// Insert all recognized texts together once (a single paste operation, no
    /// clipboard conflicts). Terminals: separated by a space, otherwise by a blank line.
    /// The processed files are deleted only if the field was confirmed editable. Otherwise they stay
    /// saved: pasted without confirmation ("Pasted - recordings remain (menu)"; Electron/web apps),
    /// only copied (password field) or app switched. The text is then under "Copy last text";
    /// if you choose that, exactly these recordings are deleted (`lastTextFiles`).
    private func finishPendingSend(_ batch: PendingBatch, target: PasteTarget) {
        sendingBatch = false
        batchStopRequested = false
        batchProgress = nil
        syncEscapeTap()
        guard !batch.texts.isEmpty else {
            pending.remove(batch.done)   // nothing recognized - nothing to lose
            if let e = batch.keptError {
                tracker.processingEnded()
                overlay.showMessage(FailureMessages.saved(AppDelegate.failure(e)))
            } else if let e = batch.discardedError {
                fail(e)   // ends processing and shows the error
            } else if batch.stopped {
                tracker.processingEnded()
                overlay.showMessage(L10n.t(.msgSomeStillSaved))
            } else {
                tracker.processingEnded()
                overlay.showMessage(L10n.t(.msgNothingRecognized))
            }
            return
        }
        let separator = TerminalSafety.isTerminal(target.bundleID) ? " " : "\n\n"
        // Show the notice from the AI step here so that "still saved" does not cover it.
        let notice = pendingNotice
        pendingNotice = nil
        let delivery = deliver(batch.texts.joined(separator: separator), to: target, savedBatch: true)
        let stillSaved = batch.keptError != nil || batch.stopped
        switch delivery {
        case .pasted(let confirmed, let replaced):
            if confirmed {
                pending.remove(batch.done)
                if replaced {
                    overlay.showMessage(L10n.t(.msgClipboardReplaced))
                } else if let n = notice {
                    overlay.showMessage(n)
                } else if stillSaved {
                    overlay.showMessage(L10n.t(.msgSomeStillSaved))
                }
            } else {
                // Pasted, but not confirmed that it arrived: better duplicated later than lost.
                lastTextFiles = batch.done
                overlay.showMessage(L10n.t(.msgPastedKept))
            }
        case .copied, .appChanged:
            // `deliver` shows the message; recordings stay until you send, delete, or copy the text.
            lastTextFiles = batch.done
        }
    }

    @objc private func deletePending() {
        guard !tracker.isRecording, !tracker.isProcessing else { return }
        // Delete only what was there when the dialog was opened (not recordings added later).
        let files = pending.files()
        guard !files.isEmpty else { return }
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)   // otherwise the dialog appears behind other windows
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t(.alertDeletePendingTitle)
        alert.informativeText = L10n.t(.alertDeletePendingText)
        alert.addButton(withTitle: L10n.t(.alertDelete))
        alert.addButton(withTitle: L10n.t(.alertCancel))
        let response = alert.runModal()
        _ = previous?.activate(options: [])   // give focus back to the previous app
        guard response == .alertFirstButtonReturn else { return }
        // A send may have started while the dialog was open.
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
    @objc private func setLanguage(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { settings.language = code }
    }
    @objc private func setTranslateTarget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = TranslateTarget(rawValue: raw) else { return }
        settings.translateTarget = t
        if tracker.isRecording { updateModeLabel() }   // adjust "-> EN" immediately
    }
    @objc private func openDictionary() { NSWorkspace.shared.open(settings.dictionaryURL) }
    @objc private func copyLastText() {
        guard let t = lastText else { return }
        // Only on this Mac (do not share via the universal clipboard).
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(t, forType: .string)
        // Text of sent but kept recordings taken: delete these recordings now (otherwise the
        // text would come twice on the next send). Not during a send (files may be in progress).
        if !lastTextFiles.isEmpty, !tracker.isProcessing {
            pending.remove(lastTextFiles)
            lastTextFiles = []
        }
    }
    /// Opens the Accessibility settings directly - without an additional system dialog window
    /// that would otherwise stay open next to the settings. Only on the very first click (also across
    /// restarts, remembered in UserDefaults) does `checkAccessibility(prompt: true)` add Utter to
    /// the list (macOS then shows its own dialog whose button leads to the settings).
    /// Every further click - or if access is already granted - opens the settings.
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
