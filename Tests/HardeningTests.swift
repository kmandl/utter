import Foundation

func terminalSafetyTests() {
    run("TerminalSafety") {
        let term = "com.apple.Terminal"
        check(TerminalSafety.sanitize("ls\nrm -rf build", bundleID: term) == "ls rm -rf build", "terminalNewline")
        check(TerminalSafety.sanitize("a\r\n\r\nb  c\rd", bundleID: "com.googlecode.iterm2") == "a b c d", "terminalCRLFAndRuns")
        check(TerminalSafety.sanitize("eins\u{2028}zwei", bundleID: "com.mitchellh.ghostty") == "eins zwei", "terminalUnicodeLineSeparator")
        check(TerminalSafety.sanitize("Hallo.", bundleID: term) == "Hallo.", "terminalSingleLineUnchanged")
        check(TerminalSafety.sanitize("a\u{1B}[201~b\tc", bundleID: term) == "a [201~b c", "terminalControlChars")
        check(TerminalSafety.sanitize("a\nb", bundleID: "com.apple.TextEdit") == "a\nb", "nonTerminalUnchanged")
        check(TerminalSafety.sanitize("a\nb  c", bundleID: nil) == "a\nb  c", "nilUnchanged")
        check(TerminalSafety.isTerminal("dev.warp.Warp-Stable"), "isTerminalWarp")
        check(!TerminalSafety.isTerminal("com.apple.terminal"), "isTerminalCaseSensitive")
    }
}

func cleanupPromptTests() {
    run("CleanupPrompt") {
        // Data minimization: no app name, no extra data – only rules and, if set, the dictionary.
        for l in [Lang.en, .de] {
            let p = CleanupPrompt.system(vocabulary: [], lang: l)
            check(!p.contains("inserted into the app") && !p.contains("eingefügt"), "promptHasNoAppLine")
            check(!p.contains("Spell these terms") && !p.contains("genau so schreiben"), "noVocabularyWhenEmpty")
        }
        check(CleanupPrompt.system(vocabulary: ["Supabase"], lang: .en).contains("Supabase"), "vocabularyOnlyWhenSet")
    }
}

func hardeningMiscTests() {
    run("RecordingFiles") {
        let n = RecordingFiles.fileName()
        check(n.hasPrefix("utter-") && n.hasSuffix(".wav"), "fileNameScheme")
        check(RecordingFiles.isRecording(n), "matchesOwnName")
        let u = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        check(RecordingFiles.isRecording("utter-\(u).wav"), "matchesLeftover")
        check(!RecordingFiles.isRecording("utter-.wav"), "rejectsEmptyMiddle")
        check(!RecordingFiles.isRecording("utter-1234.wav"), "rejectsNonUUID")
        check(!RecordingFiles.isRecording("utter-my-song.wav"), "rejectsForeignUtterFile")
        check(!RecordingFiles.isRecording("other-\(u).wav"), "rejectsOtherPrefix")
        check(!RecordingFiles.isRecording("utter-\(u).wav.txt"), "rejectsOtherSuffix")
        check(RecordingFiles.isRecording("utter-\(u).m4a"), "matchesCompressedLeftover")
        check(!RecordingFiles.isRecording("utter-.m4a"), "rejectsEmptyMiddleM4A")
        check(!RecordingFiles.isRecording("utter-\(u).mp3"), "rejectsMp3")
    }
    run("MaxDuration") {
        check(PressTracker.maxRecordingDuration == 600, "limitIs600s")
        do {
            let p = PressTracker()
            _ = p.press(at: 0)
            _ = p.revealDue(at: 0.2)
            check(p.timeLimitReached() == .finish, "holdTimeLimitFinishes")
            check(!p.isRecording, "holdIdleAfterLimit")
            check(p.release(at: 601) == .none, "releaseAfterLimitIgnored")
        }
        do {
            let p = PressTracker()
            check(p.click() == .start(handsFree: true), "handsFreeStart")
            check(p.timeLimitReached() == .finish, "handsFreeTimeLimitFinishes")
            check(p.timeLimitReached() == .none, "limitOnlyOnce")
        }
        do {
            let p = PressTracker()
            check(p.timeLimitReached() == .none, "idleIgnoresLimit")
        }
    }
    run("L10nHardening") {
        check(L10n.text(.msgNotPastedAppChanged, .en) == "App changed – not pasted (see menu)", "notPastedEnglish")
        check(L10n.text(.msgNotPastedAppChanged, .de) == "App gewechselt – nicht eingefügt (Menü)", "notPastedGerman")
        check(L10n.text(.obKeySaveFailed, .en) == "Could not save the key to the Keychain.", "keySaveFailedEnglish")
        check(L10n.text(.obKeySaveFailed, .de) == "Key konnte nicht im Schlüsselbund gespeichert werden.",
              "keySaveFailedGerman")
        let header = L10n.text(.dictionaryHeader, .en)
        let terms = header.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        check(terms.isEmpty, "dictionaryHeaderHasNoTerms")
        check(header.contains("# Example: Kubernetes"), "dictionaryHeaderExample")
    }
}

/// Utter may only delete its own recordings – never anything else on the Mac.
func deletionPolicyTests() {
    run("DeletionPolicy") {
        let tmp = "/private/var/folders/ab/xyz/T"
        let pend = "/Users/a/Library/Application Support/Utter/Pending"
        let u = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        let pendingWav = "pending-20261203-140509-\(u).wav"
        func ok(_ dir: String, _ name: String) -> Bool {
            DeletionPolicy.isAllowed(parentDir: dir, name: name, tempDir: tmp, pendingDir: pend)
        }
        // Allowed: exactly Utter's own recordings in exactly these two folders.
        check(ok(tmp, "utter-\(u).wav"), "tempRecording")
        check(ok(tmp + "/", "utter-\(u).m4a"), "tempRecordingTrailingSlash")
        check(ok(pend, pendingWav), "pendingWav")
        check(ok(pend, "pending-20261203-140509-\(u).prompt.m4a"), "pendingM4AWithMode")
        check(ok(pend, "pending-20261203-140509-\(u).converting.m4a"), "pendingConverting")
        // Forbidden: foreign names in the allowed folders.
        check(!ok(tmp, "utter-notes.wav"), "foreignUtterNameInTemp")
        check(!ok(tmp, "song.wav"), "foreignWavInTemp")
        check(!ok(tmp, pendingWav), "pendingNameInTempNotAllowed")
        check(!ok(pend, "utter-\(u).wav"), "tempNameInPendingNotAllowed")
        check(!ok(pend, "vocabulary.txt"), "dictionaryNeverDeleted")
        check(!ok(pend, "notes.txt"), "foreignFileInPending")
        // Forbidden: all other folders, including subfolders and parent folders.
        check(!ok("/Users/a/Documents", "utter-\(u).wav"), "documents")
        check(!ok("/Users/a/Desktop", pendingWav), "desktop")
        check(!ok(tmp + "/sub", "utter-\(u).wav"), "subfolderOfTemp")
        check(!ok(pend + "/sub", pendingWav), "subfolderOfPending")
        check(!ok("/Users/a/Library/Application Support/Utter", pendingWav), "parentOfPending")
        check(!ok("/", "utter-\(u).wav"), "root")
        check(!ok("", "utter-\(u).wav"), "emptyDir")
        // Forbidden: path tricks in the name.
        check(!ok(tmp, ""), "emptyName")
        check(!ok(tmp, ".."), "dotDot")
        check(!ok(tmp, "../utter-\(u).wav"), "slashInName")
        // Empty allowed folders unlock nothing.
        check(!DeletionPolicy.isAllowed(parentDir: "/", name: "utter-\(u).wav", tempDir: "/", pendingDir: "/"),
              "rootAsTempNeverAllowed")
    }
}
