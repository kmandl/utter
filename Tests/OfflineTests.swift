import Foundation

/// Fester Zeitpunkt in UTC, z. B. "2026-12-03 14:05:09".
private func utcDate(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.date(from: s)!
}

func offlineTests() {
    run("RetryPolicy") {
        check(RetryPolicy.isRetryable(httpStatus: 401), "http401KeyInvalid")
        check(RetryPolicy.isRetryable(httpStatus: 408), "http408")
        check(RetryPolicy.isRetryable(httpStatus: 429), "http429")
        check(RetryPolicy.isRetryable(httpStatus: 500), "http500")
        check(RetryPolicy.isRetryable(httpStatus: 503), "http503")
        check(RetryPolicy.isRetryable(httpStatus: 599), "http599")
        check(!RetryPolicy.isRetryable(httpStatus: 400), "http400")
        check(!RetryPolicy.isRetryable(httpStatus: 413), "http413")
        check(!RetryPolicy.isRetryable(httpStatus: 404), "http404")
        check(!RetryPolicy.isRetryable(httpStatus: 600), "http600")
        check(!RetryPolicy.isRetryable(httpStatus: 200), "http200")
        check(!RetryPolicy.isRetryable(httpStatus: 0), "http0")
        check(RetryPolicy.isRetryable(httpStatus: 300), "http300Redirect")
        check(RetryPolicy.isRetryable(httpStatus: 302), "http302CaptivePortal")
        check(RetryPolicy.isRetryable(httpStatus: 399), "http399")
        check(!RetryPolicy.isRetryable(httpStatus: 299), "http299")
        check(RetryPolicy.stopsBatch(httpStatus: 401), "stopsBatch401")
        check(RetryPolicy.stopsBatch(httpStatus: 429), "stopsBatch429")
        check(!RetryPolicy.stopsBatch(httpStatus: 408), "skipsFile408")
        check(!RetryPolicy.stopsBatch(httpStatus: 503), "skipsFile503")
        check(!RetryPolicy.stopsBatch(httpStatus: 302), "skipsFile302")
        check(RetryPolicy.cancelledURLErrorCode == -999, "cancelledCode")
        check(!RetryPolicy.isRetryable(urlErrorCode: -999), "urlCancelled")
        check(RetryPolicy.isRetryable(urlErrorCode: -1009), "urlNotConnected")
        check(RetryPolicy.isRetryable(urlErrorCode: -1001), "urlTimedOut")
        check(RetryPolicy.isRetryable(urlErrorCode: -1003), "urlCannotFindHost")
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

        check(PendingFiles.maxAge == 604800, "maxAgeSevenDays")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(3600)), "freshNotExpired")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(604800)), "exactlySevenDaysNotExpired")
        check(PendingFiles.isExpired(created: d, now: d.addingTimeInterval(604801)), "overSevenDaysExpired")
        check(!PendingFiles.isExpired(created: d, now: d.addingTimeInterval(-3600)), "futureNotExpired")
        check(PendingFiles.isExpired(created: d, now: utcDate("2026-12-10 14:05:10")), "calendarSevenDaysPlusOne")

        let older = PendingFiles.makeName(date: utcDate("2026-11-30 23:59:59"), uuid: uuid)
        check(older == "pending-20261130-235959-\(u).wav", "olderName")
        check(PendingFiles.sortedOldestFirst([name, "junk.txt", older, ".DS_Store"]) == [older, name],
              "sortedOldestFirstFiltersJunk")
        check(PendingFiles.sortedOldestFirst([]).isEmpty, "sortedEmpty")
    }
    run("L10nOffline") {
        check(L10n.text(.msgSavedOffline, .en) == "Offline – recording saved", "savedOfflineEnglish")
        check(L10n.text(.msgSavedOffline, .de) == "Offline – Aufnahme gespeichert", "savedOfflineGerman")
        check(L10n.text(.msgSavedBusy, .en) == "Groq busy – recording saved", "savedBusyEnglish")
        check(L10n.text(.msgSavedBusy, .de) == "Groq ausgelastet – Aufnahme gespeichert", "savedBusyGerman")
        check(L10n.text(.msgPendingReady, .en) == "Saved recording ready (menu)", "pendingReadyEnglish")
        check(L10n.text(.msgPendingReady, .de) == "Gespeicherte Aufnahme bereit (Menü)", "pendingReadyGerman")
        check(L10n.text(.menuSendPending, .en) == "Send saved recordings (%@)", "sendEnglish")
        check(L10n.text(.menuDeletePending, .de) == "Gespeicherte Aufnahmen löschen", "deleteGerman")
        check(L10n.text(.menuSendPending, .de) == "Gespeicherte Aufnahmen senden (%@)", "sendGerman")
        check(L10n.text(.alertDelete, .de) == "Löschen" && L10n.text(.alertCancel, .en) == "Cancel", "alertButtons")
        check(L10n.text(.msgSaveFailed, .en) == "Could not save recording", "saveFailedEnglish")
        check(L10n.text(.msgSaveFailed, .de) == "Aufnahme nicht speicherbar", "saveFailedGerman")
        check(L10n.text(.msgSomeStillSaved, .en) == "Some recordings still saved", "someStillSavedEnglish")
        check(L10n.text(.msgSomeStillSaved, .de) == "Einige Aufnahmen noch gespeichert", "someStillSavedGerman")
        check(L10n.text(.msgStillOffline, .en) == "Still offline", "stillOfflineEnglish")
        check(L10n.text(.msgStillOffline, .de) == "Noch offline", "stillOfflineGerman")
        check(L10n.text(.msgStillProcessing, .en) == "Still processing…", "stillProcessingEnglish")
        check(L10n.text(.msgStillProcessing, .de) == "Moment, verarbeite noch …", "stillProcessingGerman")
        // Overlay-Meldungen müssen in die Leiste (max. 370 pt) passen.
        var fits = true
        for k in [L10nKey.msgSavedOffline, .msgSavedBusy, .msgSavedInvalidKey, .msgPendingReady,
                  .msgSaveFailed, .msgSomeStillSaved, .msgStillOffline, .msgStillProcessing] {
            for l in [Lang.en, .de] where L10n.text(k, l).count > 40 { fits = false }
        }
        check(fits, "overlayMessagesShort")
    }
}
