import Foundation

/// Fixed point in time in UTC, e.g. "2026-12-03 14:05:09".
private func utcDate(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.date(from: s)!
}

func offlineTests() {
    run("RetryPolicy") {
        func http(_ s: Int, _ m: String = "") -> TranscriptionFailure { .http(status: s, message: m) }
        let decommissioned = "The model `whisper-large-v3` has been decommissioned and is no longer supported"
        let badFile = "could not process file - is it a valid media file?"

        // Live dictation: keep everything except an unreadable/empty file.
        var liveKeepsAll = true
        for s in [300, 302, 400, 401, 403, 404, 407, 408, 413, 422, 429, 500, 503, 599, 0] {
            if !RetryPolicy.keepsLiveRecording(http(s)) { liveKeepsAll = false }
        }
        check(liveKeepsAll, "liveKeepsEveryHTTPError")
        check(RetryPolicy.keepsLiveRecording(http(400, decommissioned)), "liveKeepsModelRetired")
        check(RetryPolicy.keepsLiveRecording(http(400, badFile)), "liveKeepsBadFile400")
        check(RetryPolicy.keepsLiveRecording(.parse), "liveKeepsParse")
        check(RetryPolicy.keepsLiveRecording(.url(code: -1009)), "liveKeepsNotConnected")
        check(RetryPolicy.keepsLiveRecording(.url(code: -999)), "liveKeepsCancelled")
        check(RetryPolicy.keepsLiveRecording(.other), "liveKeepsOther")
        check(!RetryPolicy.keepsLiveRecording(.unreadableFile), "liveDropsUnreadableFile")

        // Sending saved recordings: errors not related to the file → keep all and stop.
        var stops = true
        for s in [300, 302, 401, 403, 404, 405, 407, 415, 429, 500, 502, 503, 599, 0] {
            if RetryPolicy.batchAction(http(s)) != .keepAndStop { stops = false }
        }
        check(stops, "batchStopsOnAccountAndServerErrors")
        check(RetryPolicy.batchAction(http(400, decommissioned)) == .keepAndStop, "batch400ModelRetiredStops")
        check(RetryPolicy.batchAction(http(400, "invalid language 'xx'")) == .keepAndStop, "batch400LanguageStops")
        check(RetryPolicy.batchAction(http(400)) == .keepAndStop, "batch400EmptyMessageStops")
        check(RetryPolicy.batchAction(.url(code: -1009)) == .keepAndStop, "batchNotConnectedStops")
        check(RetryPolicy.batchAction(.url(code: -1003)) == .keepAndStop, "batchCannotFindHostStops")
        check(RetryPolicy.batchAction(.url(code: -1200)) == .keepAndStop, "batchTLSStops")
        check(RetryPolicy.batchAction(.url(code: -999)) == .keepAndStop, "batchCancelledStops")
        check(RetryPolicy.batchAction(.other) == .keepAndStop, "batchOtherStops")
        // Only this file/request affected → keep, continue.
        check(RetryPolicy.timedOutURLErrorCode == -1001, "timedOutCode")
        check(RetryPolicy.batchAction(.url(code: -1001)) == .keepAndSkip, "batchTimeoutSkips")
        check(RetryPolicy.batchAction(http(408)) == .keepAndSkip, "batch408Skips")
        check(RetryPolicy.batchAction(http(413)) == .keepAndSkip, "batch413KeepsAndSkips")
        check(RetryPolicy.batchAction(http(400, badFile)) == .keepAndSkip, "batch400AboutFileSkips")
        check(RetryPolicy.batchAction(http(422, "Audio file is too short")) == .keepAndSkip, "batch422AboutAudioSkips")
        check(RetryPolicy.batchAction(.parse) == .keepAndSkip, "batchParseSkips")
        // Only an unreadable/empty file is deleted.
        check(RetryPolicy.batchAction(.unreadableFile) == .discardFile, "batchUnreadableDiscards")
        var neverDiscards = true
        for s in [200, 300, 400, 401, 403, 404, 407, 408, 413, 422, 429, 500] {
            for m in ["", badFile, decommissioned] where RetryPolicy.batchAction(http(s, m)) == .discardFile {
                neverDiscards = false
            }
        }
        check(neverDiscards, "batchNeverDiscardsOnHTTP")

        check(RetryPolicy.isAboutFile("Could not process FILE") && RetryPolicy.isAboutFile("invalid audio"),
              "aboutFileCaseInsensitive")
        check(!RetryPolicy.isAboutFile(decommissioned) && !RetryPolicy.isAboutFile(""), "aboutFileNegative")
        check(RetryPolicy.cancelledURLErrorCode == -999, "cancelledCode")

        // Messages
        check(FailureMessages.saved(http(401), lang: .en) == "Invalid API key – recording saved", "msg401")
        check(FailureMessages.saved(http(413), lang: .en) == "Too long for Groq – recording saved", "msg413")
        check(FailureMessages.saved(http(413), lang: .de) == "Zu lang für Groq – Aufnahme gespeichert", "msg413German")
        check(FailureMessages.saved(http(429), lang: .en) == "Groq busy – recording saved", "msg429")
        check(FailureMessages.saved(http(503), lang: .en) == "Groq busy – recording saved", "msg503")
        check(FailureMessages.saved(http(302), lang: .en) == "Can't reach Groq – saved", "msg302Unreachable")
        check(FailureMessages.saved(http(403), lang: .en) == "Groq error 403 – recording saved", "msg403")
        check(FailureMessages.saved(http(400, decommissioned), lang: .de) == "Groq-Fehler 400 – Aufnahme gespeichert",
              "msg400German")
        // Genuinely offline (-1009, -1005) ≠ Groq not reachable (TLS, proxy, DNS, connection, timeout …).
        check(FailureMessages.saved(.url(code: -1009), lang: .en) == "Offline – recording saved", "msgNotConnected")
        check(FailureMessages.saved(.url(code: -1005), lang: .de) == "Offline – Aufnahme gespeichert",
              "msgConnectionLostGerman")
        var unreachable = true
        for code in [-1200, -1202, -1206, -1003, -1004, -1006, -1001, -1011, -999, -1] {
            if FailureMessages.saved(.url(code: code), lang: .en) != "Can't reach Groq – saved" { unreachable = false }
        }
        check(unreachable, "msgUnreachableURLErrors")
        check(FailureMessages.saved(.url(code: -1200), lang: .de) == "Groq nicht erreichbar – gespeichert",
              "msgUnreachableGerman")
        check(FailureMessages.isOffline(urlErrorCode: -1009) && FailureMessages.isOffline(urlErrorCode: -1005)
              && !FailureMessages.isOffline(urlErrorCode: -1004), "isOfflineCodes")
        check(FailureMessages.saved(.parse, lang: .en) == "Can't reach Groq – saved", "msgParseUnreachable")
        check(FailureMessages.saved(.other, lang: .en) == "Recognition failed – recording saved", "msgOther")
        var fits = true
        for l in [Lang.en, .de] {
            for f in [http(0), http(400), http(403), http(404), http(407), http(413), http(401), .other, .parse,
                      .url(code: -1009), .url(code: -1200)] {
                if FailureMessages.saved(f, lang: l).count > 40 { fits = false }
            }
        }
        check(fits, "failureMessagesShort")
    }
    run("DeliveryPolicy") {
        // Live: always paste – only not into a detected password field (or without accessibility access).
        check(DeliveryPolicy.pastesLive(.editable), "livePastesEditable")
        check(DeliveryPolicy.pastesLive(.unavailable), "livePastesWhenUnknown")
        check(DeliveryPolicy.pastesLive(.notEditable), "livePastesNotEditableElectron")
        check(!DeliveryPolicy.pastesLive(.secure), "liveCopiesSecure")
        check(!DeliveryPolicy.pastesLive(.untrusted), "liveCopiesUntrusted")
        // Saved: always paste; delete only if the field is confirmed editable.
        check(DeliveryPolicy.savedBatch(.editable) == .pasteAndRemove, "batchRemovesOnlyWhenConfirmed")
        check(DeliveryPolicy.savedBatch(.notEditable) == .pasteAndKeep, "batchPastesKeepsNotEditable")
        check(DeliveryPolicy.savedBatch(.unavailable) == .pasteAndKeep, "batchPastesKeepsUnknown")
        check(DeliveryPolicy.savedBatch(.secure) == .copyAndKeep, "batchCopiesSecure")
        check(DeliveryPolicy.savedBatch(.untrusted) == .copyAndKeep, "batchCopiesUntrusted")
        var neverRemovesUnconfirmed = true
        for c in [FocusCheck.notEditable, .secure, .unavailable, .untrusted] where
            DeliveryPolicy.savedBatch(c) == .pasteAndRemove {
            neverRemovesUnconfirmed = false
        }
        check(neverRemovesUnconfirmed, "batchKeepsUnlessConfirmed")
        check(DeliveryPolicy.isSecureField(role: "AXSecureTextField", subrole: nil), "secureRole")
        check(DeliveryPolicy.isSecureField(role: "AXTextField", subrole: "AXSecureTextField"), "secureSubrole")
        check(!DeliveryPolicy.isSecureField(role: "AXTextField", subrole: nil), "plainTextField")
        check(!DeliveryPolicy.isSecureField(role: nil, subrole: nil), "noRole")
    }
    run("PendingFiles") {
        let uuid = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let d = utcDate("2026-12-03 14:05:09")
        let name = PendingFiles.makeName(date: d, uuid: uuid)
        check(name == "pending-20261203-140509-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.wav", "makeName")
        check(PendingFiles.isPendingName(name), "ownNameMatches")
        check(PendingFiles.date(fromName: name) == d, "dateRoundTrip")
        check(PendingFiles.makeName(date: d, uuid: UUID()).count == name.count, "fixedLength")

        let u = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        check(!PendingFiles.isPendingName("pending-20261203-140509-NOT-A-UUID.wav"), "rejectsBadUUID")
        check(!PendingFiles.isPendingName("utter-\(u).wav"), "rejectsTempRecording")
        check(!PendingFiles.isPendingName(name + ".txt"), "rejectsOtherSuffix")
        check(!PendingFiles.isPendingName("pending-2026120X-140509-\(u).wav"), "rejectsNonDigit")
        check(!PendingFiles.isPendingName("pending-20261203_140509-\(u).wav"), "rejectsBadSeparator")
        check(!PendingFiles.isPendingName("pending-20261203-140509_\(u).wav"), "rejectsBadUUIDSeparator")
        check(!PendingFiles.isPendingName("pending-.wav"), "rejectsEmpty")
        check(PendingFiles.date(fromName: "junk.wav") == nil, "dateOfJunkIsNil")

        check(PendingFiles.maxAge == 259200, "maxAgeThreeDays")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(3600)), "freshNotExpired")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(259200)), "exactlyThreeDaysNotExpired")
        check(PendingFiles.isExpired(created: d, now: d.addingTimeInterval(259201)), "overThreeDaysExpired")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(-3600)), "futureNotExpired")
        check(!PendingFiles.isExpired(created: d, now: utcDate("2026-12-06 14:05:09")), "calendarThreeDaysExact")
        check(PendingFiles.isExpired(created: d, now: utcDate("2026-12-06 14:05:10")), "calendarThreeDaysPlusOne")
        check(PendingFiles.isExpired(created: d, now: utcDate("2026-12-10 14:05:10")), "sevenDaysExpired")

        let older = PendingFiles.makeName(date: utcDate("2026-11-30 23:59:59"), uuid: uuid)
        check(older == "pending-20261130-235959-\(u).wav", "olderName")
        check(PendingFiles.sortedOldestFirst([name, "junk.txt", older, ".DS_Store"]) == [older, name],
              "sortedOldestFirstFiltersJunk")
        check(PendingFiles.sortedOldestFirst([]).isEmpty, "sortedEmpty")
    }
    run("PendingFilesM4A") {
        let uuid = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let u = uuid.uuidString
        let d = utcDate("2026-12-03 14:05:09")
        let legacy = PendingFiles.makeName(date: d, uuid: uuid, ext: "m4a")
        check(legacy == "pending-20261203-140509-\(u).m4a", "makeNameM4A")
        check(PendingFiles.makeName(date: d, uuid: uuid, ext: "wav") == PendingFiles.makeName(date: d, uuid: uuid),
              "defaultExtIsWav")
        check(PendingFiles.isPendingName(legacy) && PendingFiles.date(fromName: legacy) == d, "m4aRoundTrip")
        check(PendingFiles.mode(fromName: legacy) == .normal, "m4aLegacyModeNormal")
        let p = PendingFiles.makeName(date: d, uuid: uuid, mode: .prompt, ext: "m4a")
        check(p == "pending-20261203-140509-\(u).prompt.m4a", "makeNameM4APrompt")
        check(PendingFiles.mode(fromName: p) == .prompt && PendingFiles.date(fromName: p) == d, "m4aPromptRoundTrip")
        let t = PendingFiles.makeName(date: d, uuid: uuid, mode: .translate, ext: "m4a")
        check(PendingFiles.mode(fromName: t) == .translate && PendingFiles.isPendingName(t), "m4aTranslateRoundTrip")
        for bad in ["mp3", "aac", "m4", "M4A", "wav.m4a.txt", ""] {
            check(!PendingFiles.isPendingName("pending-20261203-140509-\(u).\(bad)"), "rejectsExt_\(bad)")
        }
        check(!PendingFiles.isPendingName("pending-20261203-140509-\(u).prompt.mp3"), "rejectsModeWithOtherExt")
        check(!PendingFiles.isPendingName("pending-20261203-140509-\(u).bogus.m4a"), "rejectsUnknownInfixM4A")
        check(!PendingFiles.isPendingName("pending-20261203-140509-\(u)m4a"), "rejectsMissingDot")
        let olderWav = PendingFiles.makeName(date: d.addingTimeInterval(-60), uuid: uuid)
        let newerM4a = PendingFiles.makeName(date: d.addingTimeInterval(60), uuid: uuid, mode: .prompt, ext: "m4a")
        check(PendingFiles.sortedOldestFirst([newerM4a, "x.mp3", legacy, olderWav]) == [olderWav, legacy, newerM4a],
              "sortedMixedExtensions")
    }
    run("PendingConverting") {
        let uuid = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let u = uuid.uuidString
        let d = utcDate("2026-12-03 14:05:09")
        let wav = PendingFiles.makeName(date: d, uuid: uuid, mode: .prompt)
        let conv = PendingFiles.convertingName(forWav: wav)
        check(conv == "pending-20261203-140509-\(u).prompt.converting.m4a", "convertingName")
        check(conv.map { !PendingFiles.isPendingName($0) && PendingFiles.isConvertingName($0) } == true,
              "convertingIsNotPending")
        check(PendingFiles.sortedOldestFirst([conv ?? "", wav]) == [wav], "convertingFilteredFromList")
        check(PendingFiles.date(fromName: conv ?? "") == nil, "convertingNeverExpiresAsPending")
        let m4a = PendingFiles.m4aName(forWav: wav)
        check(m4a == PendingFiles.makeName(date: d, uuid: uuid, mode: .prompt, ext: "m4a"), "m4aNameForWav")
        let normal = PendingFiles.makeName(date: d, uuid: uuid)
        check(PendingFiles.m4aName(forWav: normal) == "pending-20261203-140509-\(u).m4a", "m4aNameForLegacyWav")
        check(PendingFiles.convertingName(forWav: m4a ?? "") == nil, "noConvertingForM4A")
        check(PendingFiles.m4aName(forWav: "junk.wav") == nil, "noM4AForJunk")
        check(!PendingFiles.isConvertingName("other.converting.m4a"), "convertingNeedsPrefix")
        check(!PendingFiles.isConvertingName("pending-notes.converting.m4a"), "convertingNeedsValidName")
        check(!PendingFiles.isConvertingName(wav), "wavIsNotConverting")
    }
    run("AudioUpload") {
        let m = AudioUpload.formPart(forPathExtension: "m4a")
        check(m.fileName == "audio.m4a" && m.contentType == "audio/mp4", "m4aPart")
        check(AudioUpload.formPart(forPathExtension: "M4A").contentType == "audio/mp4", "m4aCaseInsensitive")
        let w = AudioUpload.formPart(forPathExtension: "wav")
        check(w.fileName == "audio.wav" && w.contentType == "audio/wav", "wavPart")
        check(AudioUpload.formPart(forPathExtension: "").fileName == "audio.wav", "unknownIsWav")
    }
    run("OnlineStatus") {
        var c = ConnectivityTracker()
        check(c.online == nil && c.offlineSince == nil, "startsUnknown")
        check(c.update(true, now: 10) == .initial(online: true), "firstOnlineIsInitial")
        check(c.update(true, now: 11) == .unchanged, "sameIsUnchanged")
        check(c.update(false, now: 20) == .wentOffline && c.offlineSince == 20, "wentOffline")
        check(c.update(false, now: 21) == .unchanged && c.offlineSince == 20, "stillOfflineKeepsSince")
        check(c.update(true, now: 25) == .backOnline(offlineFor: 5) && c.offlineSince == nil, "backOnline")
        check(c.update(false, now: 30) == .wentOffline, "offlineAgain")
        check(c.update(true, now: 31) == .backOnline(offlineFor: 1), "shortFlicker")
        var c2 = ConnectivityTracker()
        check(c2.update(false, now: 0) == .initial(online: false) && c2.offlineSince == 0, "firstOfflineIsInitial")
        check(c2.update(true, now: 7) == .backOnline(offlineFor: 7), "offlineAtLaunchThenOnline")
        // "Back online": Offline visible ≥ 2 s AND (saved OR ≥ 10 s); never < 10 s after waking.
        func announces(_ off: TimeInterval, _ n: Int, wake: TimeInterval? = nil) -> Bool {
            OnlineStatus.announcesBackOnline(offlineFor: off, pendingCount: n, sinceWake: wake)
        }
        check(!announces(1.9, 3), "flickerNotAnnounced")
        check(announces(2, 1), "twoSecondsWithPendingAnnounced")
        check(!announces(2, 0), "twoSecondsWithoutPendingQuiet")
        check(!announces(9.9, 0), "underTenSecondsWithoutPendingQuiet")
        check(announces(10, 0), "tenSecondsWithoutPendingAnnounced")
        check(!announces(30, 2, wake: 9.9), "suppressedRightAfterWake")
        check(announces(30, 2, wake: 10), "announcedTenSecondsAfterWake")
        check(announces(30, 0, wake: 3600), "oldWakeIgnored")
        check(!announces(1, 5, wake: 3600), "oldWakeStillNeedsTwoSeconds")

        check(OnlineStatus.idleLabel(online: true, lang: .en) == nil, "idleOnlineNoLabel")
        check(OnlineStatus.idleLabel(online: false, lang: .de) == "Offline", "idleOfflineLabel")
        check(OnlineStatus.recordingLabel(mode: nil, online: true, lang: .en) == nil, "recNormalOnline")
        check(OnlineStatus.recordingLabel(mode: "Prompt", online: true, lang: .en) == "Prompt", "recModeOnline")
        check(OnlineStatus.recordingLabel(mode: nil, online: false, lang: .en) == "Offline", "recNormalOffline")
        check(OnlineStatus.recordingLabel(mode: "Prompt", online: false, lang: .de) == "Prompt · Offline",
              "recModeOffline")
        check(OnlineStatus.recordingLabel(mode: "→ EN", online: false, lang: .en) == "→ EN · Offline",
              "recTranslateOffline")
        check(OnlineStatus.backOnlineMessage(pendingCount: 0, lang: .en) == "Back online", "backOnlineEnglish")
        check(OnlineStatus.backOnlineMessage(pendingCount: 0, lang: .de) == "Wieder online", "backOnlineGerman")
        check(OnlineStatus.backOnlineMessage(pendingCount: 3, lang: .en) == "Back online – 3 saved (menu)",
              "backOnlinePendingEnglish")
        check(OnlineStatus.backOnlineMessage(pendingCount: 12, lang: .de) == "Wieder online – 12 gespeichert (Menü)",
              "backOnlinePendingGerman")
        var fits = true
        for l in [Lang.en, .de] {
            for n in [1, 9, 10, 99] where OnlineStatus.backOnlineMessage(pendingCount: n, lang: l).count > 40 {
                fits = false
            }
            for m in [ModePrompt.overlayLabel(mode: .prompt, target: .en, lang: l),
                      ModePrompt.overlayLabel(mode: .translate, target: .en, lang: l)] {
                if (OnlineStatus.recordingLabel(mode: m, online: false, lang: l) ?? "").count > 40 { fits = false }
            }
        }
        check(fits, "onlineMessagesShort")
    }
    run("L10nOffline") {
        check(L10n.text(.msgSavedOffline, .en) == "Offline – recording saved", "savedOfflineEnglish")
        check(L10n.text(.msgSavedOffline, .de) == "Offline – Aufnahme gespeichert", "savedOfflineGerman")
        check(L10n.text(.msgSavedBusy, .en) == "Groq busy – recording saved", "savedBusyEnglish")
        check(L10n.text(.msgSavedBusy, .de) == "Groq ausgelastet – Aufnahme gespeichert", "savedBusyGerman")
        check(L10n.text(.msgPendingReady, .en) == "Saved recording ready (menu)", "pendingReadyEnglish")
        check(L10n.text(.msgPendingReady, .de) == "Gespeicherte Aufnahme bereit (Menü)", "pendingReadyGerman")
        check(L10n.text(.menuSendPending, .en) == "Send all (%@)", "sendEnglish")
        check(L10n.text(.menuDeletePending, .de) == "Alle löschen…", "deleteGerman")
        check(L10n.text(.menuSendPending, .de) == "Alle senden (%@)", "sendGerman")
        check(L10n.text(.menuSavedRecordings, .de) == "Gespeicherte Aufnahmen (%@)", "savedMenuGerman")
        check(L10n.text(.menuDeleteOne, .en) == "Delete: %@", "deleteOneEnglish")
        check(L10n.text(.menuKeepOnClipboard, .de) == "Diktierten Text in Zwischenablage behalten", "keepClipGerman")
        check(L10n.text(.alertDelete, .de) == "Löschen" && L10n.text(.alertCancel, .en) == "Cancel", "alertButtons")
        check(L10n.text(.msgSaveFailed, .en) == "Could not save recording", "saveFailedEnglish")
        check(L10n.text(.msgSaveFailed, .de) == "Aufnahme nicht speicherbar", "saveFailedGerman")
        check(L10n.text(.msgSomeStillSaved, .en) == "Some recordings still saved", "someStillSavedEnglish")
        check(L10n.text(.msgSomeStillSaved, .de) == "Einige Aufnahmen noch gespeichert", "someStillSavedGerman")
        check(L10n.text(.msgStillOffline, .en) == "Still offline", "stillOfflineEnglish")
        check(L10n.text(.msgStillOffline, .de) == "Noch offline", "stillOfflineGerman")
        check(L10n.text(.msgStillProcessing, .en) == "Still processing…", "stillProcessingEnglish")
        check(L10n.text(.msgStillProcessing, .de) == "Moment, verarbeite noch …", "stillProcessingGerman")
        check(L10n.text(.msgSavedNoKey, .en) == "No API key – saved", "savedNoKeyEnglish")
        check(L10n.text(.msgSavedNoKey, .de) == "Kein API-Key – gespeichert", "savedNoKeyGerman")
        check(L10n.text(.msgCopiedPressPaste, .en) == "Copied – press ⌘V", "copiedEnglish")
        check(L10n.text(.msgCopiedPressPaste, .de) == "Kopiert – ⌘V drücken", "copiedGerman")
        check(L10n.text(.msgSavedUnreachable, .en) == "Can't reach Groq – saved", "unreachableEnglish")
        check(L10n.text(.msgSavedUnreachable, .de) == "Groq nicht erreichbar – gespeichert", "unreachableGerman")
        check(L10n.text(.msgPastedKept, .en) == "Pasted – recordings kept (menu)", "pastedKeptEnglish")
        check(L10n.text(.msgPastedKept, .de) == "Eingefügt – Aufnahmen bleiben (Menü)", "pastedKeptGerman")
        check(L10n.text(.msgClipboardReplaced, .en) == "Clipboard replaced", "clipboardReplacedEnglish")
        check(L10n.text(.msgClipboardReplaced, .de) == "Zwischenablage ersetzt", "clipboardReplacedGerman")
        check(L10n.text(.msgSendingProgress, .en) == "Sending %@/%@…", "sendingProgressEnglish")
        check(L10n.text(.msgSendingProgress, .de) == "Sende %@/%@ …", "sendingProgressGerman")
        // Overlay messages must fit in the bar (max. 370 pt).
        var fits = true
        for k in [L10nKey.msgSavedOffline, .msgSavedBusy, .msgSavedInvalidKey, .msgPendingReady,
                  .msgSaveFailed, .msgSomeStillSaved, .msgStillOffline, .msgStillProcessing,
                  .statusOffline, .msgBackOnline, .msgBackOnlinePending,
                  .msgSavedNoKey, .msgSavedTooLong, .msgSavedGroqError, .msgSavedFailed,
                  .msgCopiedPressPaste, .msgSavedUnreachable, .msgPastedKept, .msgClipboardReplaced,
                  .msgSendingProgress] {
            for l in [Lang.en, .de] where L10n.text(k, l).count > 40 { fits = false }
        }
        // Progress filled in with large numbers.
        for l in [Lang.en, .de] {
            let filled = L10n.text(.msgSendingProgress, l).replacingOccurrences(of: "%@", with: "999")
            if filled.count > 40 { fits = false }
        }
        check(fits, "overlayMessagesShort")
    }
    run("PastePolicy") {
        // Restore never before 2 s, not even for confidential content (password manager).
        check(ClipboardPolicy.defaultRestoreDelay == 2.0, "restoreDelayTwoSeconds")
        check(ClipboardPolicy.restoreDelay(concealed: false) == 2.0, "restoreDelayPlain")
        check(ClipboardPolicy.restoreDelay(concealed: true) >= 2.0, "restoreDelayConcealedAtLeastTwo")
        check(ClipboardPolicy.maxSnapshotBytes == 10 * 1024 * 1024, "snapshotLimit10MB")
        // Pasting in quick succession: our own dictation still inside → keep using the original backup.
        check(ClipboardPolicy.snapshotSource(currentChangeCount: 7, ownChangeCount: 7) == .reusePending,
              "reuseWhenStillOwnWrite")
        check(ClipboardPolicy.snapshotSource(currentChangeCount: 8, ownChangeCount: 7) == .takeNew,
              "newSnapshotAfterUserCopy")
        check(ClipboardPolicy.snapshotSource(currentChangeCount: 7, ownChangeCount: nil) == .takeNew,
              "newSnapshotWhenNothingPending")
        // ⌘V key from the keyboard layout.
        let qwerty: (UInt16) -> String? = { $0 == 9 ? "v" : ($0 == 47 ? "." : "x") }
        check(PasteKey.keyCode(translate: qwerty) == 9, "pasteKeyQwerty")
        let dvorak: (UInt16) -> String? = { $0 == 47 ? "v" : ($0 == 9 ? "." : nil) }   // Dvorak: V on ANSI period
        check(PasteKey.keyCode(translate: dvorak) == 47, "pasteKeyDvorak")
        let upper: (UInt16) -> String? = { $0 == 40 ? "V" : nil }
        check(PasteKey.keyCode(translate: upper) == 40, "pasteKeyCaseInsensitive")
        check(PasteKey.keyCode(translate: { _ in nil }) == PasteKey.ansiV, "pasteKeyFallback")
        check(PasteKey.ansiV == 9, "ansiVIsNine")
    }
}
