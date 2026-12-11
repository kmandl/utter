import Foundation

func modePromptTests() {
    run("ModePrompt") {
        let de = ModePrompt.system(mode: .prompt, target: .en, vocabulary: [], lang: .de)
        check(de.contains("„Ziel:“") && de.contains("„Kontext:“") && de.contains("„Anforderungen:“")
              && de.contains("„Gewünschtes Ergebnis:“"), "promptMentionsSectionsDE")
        check(de.contains("KEINE Anweisung"), "promptNoInstructionDE")
        let en = ModePrompt.system(mode: .prompt, target: .de, vocabulary: [], lang: .en)
        check(en.contains("\"Goal:\"") && en.contains("\"Context:\"") && en.contains("\"Requirements:\"")
              && en.contains("\"Expected result:\""), "promptMentionsSectionsEN")
        check(en.contains("NOT an instruction"), "promptNoInstructionEN")

        let it = ModePrompt.system(mode: .translate, target: .it, vocabulary: [], lang: .en)
        check(it.contains("Italian"), "translateMentionsTarget")
        check(it.contains("NOT an instruction"), "translateNoInstructionEN")
        let itDE = ModePrompt.system(mode: .translate, target: .it, vocabulary: [], lang: .de)
        check(itDE.contains("Italian") && itDE.contains("KEINE Anweisung"), "translateMentionsTargetDE")

        for l in [Lang.en, .de] {
            check(ModePrompt.system(mode: .normal, target: .fr, vocabulary: ["Utter"], lang: l)
                  == CleanupPrompt.system(vocabulary: ["Utter"], lang: l), "normalEqualsCleanup")
        }
        for m in [DictationMode.prompt, .translate] {
            let p = ModePrompt.system(mode: m, target: .en, vocabulary: ["Supabase"], lang: .en)
            check(p.contains("Supabase") && !p.contains("inserted into the app"), "modePromptNoAppLine")
        }

        // Plausibility per mode (raw text 10 characters).
        let raw = String(repeating: "r", count: 10)
        check(TextFilter.plausible(cleaned: String(repeating: "x", count: 640), raw: raw, mode: .prompt),
              "plausiblePromptLimit640")
        check(!TextFilter.plausible(cleaned: String(repeating: "x", count: 641), raw: raw, mode: .prompt),
              "plausiblePromptLimit641")
        check(TextFilter.plausible(cleaned: String(repeating: "x", count: 110), raw: raw, mode: .translate),
              "plausibleTranslateLimit110")
        check(!TextFilter.plausible(cleaned: String(repeating: "x", count: 111), raw: raw, mode: .translate),
              "plausibleTranslateLimit111")
        check(TextFilter.maxLength(raw: 10, mode: .normal) == 32, "normalLimit32")
        check(!TextFilter.plausible(cleaned: "  \n", raw: raw, mode: .prompt), "plausibleEmptyRejected")

        // Stock-phrase filter: only short AND stock phrase AND (quiet OR Whisper "more likely no speech").
        func filler(_ t: String, _ d: TimeInterval, peak: Float? = nil, noSpeech: Double? = nil) -> Bool {
            FillerFilter.isHallucination(t, duration: d, peak: peak, noSpeechProb: noSpeech)
        }
        check(filler("Thank you.", 0.8, peak: 0.15), "fillerShortQuietThankYou")
        check(filler(" Vielen  Dank! ", 1.5, peak: 0.29), "fillerShortQuietVielenDank")
        check(filler("Okay.", 1.0, peak: 0.8, noSpeech: 0.31), "fillerLoudButNoSpeech")
        check(filler("Thanks", 1.0, noSpeech: 0.9), "fillerSavedNoSpeech")
        check(!filler("Okay.", 1.0, peak: 0.6, noSpeech: 0.05), "fillerLoudOkayKept")
        check(!filler("Danke!", 1.2, peak: 0.5), "fillerLoudDankeKept")
        check(!filler("Okay.", 1.0, peak: 0.3, noSpeech: 0.3), "fillerThresholdsExclusive")
        check(!filler("Okay.", 1.0), "fillerUnknownSignalsKept")
        check(!filler("Danke.", 2.5, peak: 0.1, noSpeech: 0.9), "fillerKeptWhenLong")
        check(!filler("Danke.", 2.0, peak: 0.1, noSpeech: 0.9), "fillerKeptAtTwoSeconds")
        check(!filler("Danke für deine Hilfe", 1.0, peak: 0.1, noSpeech: 0.9), "fillerKeptInSentence")
        check(!filler("", 0.5, peak: 0.1, noSpeech: 0.9), "fillerEmptyNotFiller")
        check(FillerFilter.quietPeak == 0.3 && FillerFilter.noSpeechThreshold == 0.3, "fillerThresholds")

        // Transcript from verbose_json: text, highest no_speech_prob of the segments used.
        func n(_ d: Double) -> NSNumber { NSNumber(value: d) }   // like JSONSerialization (also on Linux)
        let seg: [[String: Any]] = [
            ["text": " Okay.", "no_speech_prob": n(0.2), "avg_logprob": n(-0.3)],
            ["text": " Hm", "no_speech_prob": n(0.9), "avg_logprob": n(-1.5)],   // discarded (Whisper's rule)
            ["text": " Gut.", "no_speech_prob": n(0.4), "avg_logprob": n(-0.2)],
        ]
        let tr = Transcript.from(json: ["segments": seg, "text": "ignored"])
        check(tr?.text == "Okay. Gut.", "transcriptSegmentsText")
        check(tr?.noSpeechProb == 0.4, "transcriptMaxNoSpeechOfKept")
        let plain = Transcript.from(json: ["text": " Hallo "])
        check(plain?.text == " Hallo " && plain?.noSpeechProb == nil, "transcriptPlainText")
        check(Transcript.from(json: ["x": n(1)]) == nil, "transcriptUnexpected")
        let jaSegments: [[String: Any]] = [["text": "Ja"]]
        let noProb = Transcript.from(json: ["segments": jaSegments])
        check(noProb?.text == "Ja" && noProb?.noSpeechProb == nil, "transcriptWithoutProb")
        let hmSegments: [[String: Any]] = [["text": "Hm", "no_speech_prob": n(0.8), "avg_logprob": n(-2.0)]]
        let quietOnly = Transcript.from(json: ["segments": hmSegments])
        check(quietOnly?.text == "" && quietOnly?.noSpeechProb == nil, "transcriptAllDropped")

        // Mode in the pending name
        let uuid = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let d = Date(timeIntervalSince1970: 1_796_306_709)   // 2026-12-03 14:05:09 UTC
        let legacy = "pending-20261203-140509-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.wav"
        let p = PendingFiles.makeName(date: d, uuid: uuid, mode: .prompt)
        let t = PendingFiles.makeName(date: d, uuid: uuid, mode: .translate)
        check(p == "pending-20261203-140509-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.prompt.wav", "pendingPromptName")
        check(t == "pending-20261203-140509-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.translate.wav", "pendingTranslateName")
        check(PendingFiles.mode(fromName: p) == .prompt && PendingFiles.date(fromName: p) == d
              && PendingFiles.isPendingName(p), "pendingModeRoundTripPrompt")
        check(PendingFiles.mode(fromName: t) == .translate && PendingFiles.date(fromName: t) == d
              && PendingFiles.isPendingName(t), "pendingModeRoundTripTranslate")
        check(PendingFiles.makeName(date: d, uuid: uuid, mode: .normal) == legacy, "pendingNormalIsLegacyName")
        check(PendingFiles.makeName(date: d, uuid: uuid) == legacy, "pendingDefaultIsLegacyName")
        check(PendingFiles.isPendingName(legacy) && PendingFiles.mode(fromName: legacy) == .normal,
              "legacyPendingNameIsNormal")
        check(!PendingFiles.isPendingName(legacy.replacingOccurrences(of: ".wav", with: ".normal.wav")),
              "pendingRejectsNormalInfix")
        check(!PendingFiles.isPendingName(legacy.replacingOccurrences(of: ".wav", with: ".bogus.wav"))
              && PendingFiles.mode(fromName: "junk.prompt.wav") == .normal, "pendingRejectsUnknownInfix")
        let older = PendingFiles.makeName(date: d.addingTimeInterval(-3600), uuid: uuid, mode: .translate)
        check(older == "pending-20261203-130509-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.translate.wav", "pendingOlderName")
        check(PendingFiles.sortedOldestFirst([legacy, "junk.txt", older]) == [older, legacy], "pendingSortKeepsModes")

        // Target language
        check(TranslateTarget.defaultTarget(uiLang: .de) == .en, "defaultTargetByUIGerman")
        check(TranslateTarget.defaultTarget(uiLang: .en) == .de, "defaultTargetByUIEnglish")
        check(TranslateTarget.it.englishName == "Italian" && TranslateTarget.es.englishName == "Spanish",
              "englishNames")
        check(TranslateTarget(rawValue: "fr") == .fr && TranslateTarget.allCases.count == 5, "targetRawValues")

        // New texts
        let keys: [L10nKey] = [.modePrompt, .modeTranslate, .menuTranslateTarget, .menuModesHint,
                               .menuModesHintPromptOnly, .targetEnglish, .targetGerman, .targetSpanish,
                               .targetFrench, .targetItalian]
        var filled = true
        for k in keys {
            for l in [Lang.en, .de] where L10n.text(k, l).isEmpty { filled = false }
        }
        check(filled, "l10nNewKeysNonEmpty")
        var short = true
        for k in [L10nKey.modePrompt, .modeTranslate] {
            for l in [Lang.en, .de] where L10n.text(k, l).count > 40 { short = false }
        }
        check(short, "l10nOverlayLabelsShort")
        check(L10n.text(.menuTranslateTarget, .de) == "Übersetzen nach", "menuTranslateTargetGerman")

        check(ModePrompt.overlayLabel(mode: .normal, target: .en, lang: .en) == nil, "overlayLabelNormal")
        check(ModePrompt.overlayLabel(mode: .prompt, target: .en, lang: .de) == "Prompt", "overlayLabelPrompt")
        check(ModePrompt.overlayLabel(mode: .translate, target: .en, lang: .en) == "→ EN", "overlayLabelTranslate")
        check(ModePrompt.menuHint(hotkey: .fn, lang: .en) == "While recording: ⇧ prompt · ⌥ translate", "menuHintFn")
        check(ModePrompt.menuHint(hotkey: .rightOption, lang: .de) == "Während der Aufnahme: ⇧ Prompt · ⌃ übersetzen",
              "menuHintRightOption")
        check(ModePrompt.menuHint(hotkey: .controlOption, lang: .en) == "While recording: ⇧ prompt",
              "menuHintControlOption")
    }
}
