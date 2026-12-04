import Foundation

/// Oberflächensprache. Unterstützt werden Englisch (Standard) und Deutsch.
enum Lang {
    case en, de

    /// Wählt die erste unterstützte Sprache aus der Systemliste (z. B. `Locale.preferredLanguages`).
    /// "de", "de-AT", "de_CH" → .de; "en…" → .en; alles andere wird übersprungen; sonst .en.
    static func detect(_ preferred: [String]) -> Lang {
        for raw in preferred {
            let code = raw.lowercased()
            if code == "de" || code.hasPrefix("de-") || code.hasPrefix("de_") { return .de }
            if code == "en" || code.hasPrefix("en-") || code.hasPrefix("en_") { return .en }
        }
        return .en
    }
}

/// Ein Fall pro sichtbarem Text. Texte mit `%@` werden über `L10n.t(_:_:)` befüllt.
enum L10nKey: CaseIterable {
    // Bearbeiten-Menü
    case editMenu, cut, copy, paste, selectAll
    // Overlay-Meldungen und Fehler
    case msgMicDenied, msgMicUnavailable, msgNothingHeard, msgNoAPIKey, msgNothingRecognized
    case msgSavedHint, msgLoginFailed, msgNotPastedAppChanged
    case errParse, errRecordStart
    case errGeneric, errInvalidKey, errTooLong, errRateLimit, errHTTP, errOffline
    // Aufbewahrte Aufnahmen (offline)
    case msgSavedOffline, msgSavedBusy, msgSavedInvalidKey, msgPendingReady, msgSaveFailed, msgSomeStillSaved
    case msgModeFailed, msgCleanupFailed, msgStillOffline, msgStillProcessing
    case menuSendPending, menuDeletePending
    case alertDeletePendingTitle, alertDeletePendingText, alertDelete, alertCancel
    // Menü-Infozeilen
    case menuHoldToSpeak, menuTapHint, menuNoKeyWarning, menuNoAccessWarning
    // Menüpunkte
    case menuCleanup, cleanupOff, cleanupQuality, cleanupVolume, menuLanguage, langAuto, langGerman, langEnglish
    case menuKey, menuSounds, menuAlwaysShowBar, menuEditDictionary, menuCopyLast
    case menuOpenAccessibility, menuLaunchAtLogin, menuQuit
    // Tastenwahl
    case keyFnHint
    case keyFnTitle, keyRightOptionTitle, keyRightCommandTitle, keyControlOptionTitle
    case keyFnShort, keyRightOptionShort, keyRightCommandShort, keyControlOptionShort
    // Einrichtungs-Assistent
    case menuSetup, obWindowTitle, obKeyTitle, obKeyDesc, obKeySave, obKeyGet
    case obMicTitle, obMicDesc, obAllow, obOpenSettings, obAccTitle, obAccDesc
    case obKeyChoiceTitle, obKeyChoiceDesc, obOpenKeyboard, obDone, obKeySaveFailed
    // Wörterbuch-Datei (Kopfzeilen)
    case dictionaryHeader
    // Modi (Prompt / Übersetzen)
    case modePrompt, modeTranslate, menuTranslateTarget, menuModesHint, menuModesHintPromptOnly
    case targetEnglish, targetGerman, targetSpanish, targetFrench, targetItalian
}

enum L10n {
    /// Aktuelle Sprache; wird beim Start aus `Locale.preferredLanguages` gesetzt.
    static var lang: Lang = .en

    static func t(_ k: L10nKey) -> String { text(k, lang) }

    /// Mit Platzhaltern (`%@`), z. B. `L10n.t(.menuHoldToSpeak, "fn")`.
    static func t(_ k: L10nKey, _ args: String...) -> String {
        String(format: text(k, lang), arguments: args.map { $0 as CVarArg })
    }

    static func text(_ k: L10nKey, _ l: Lang) -> String {
        let p = pair(k)
        switch l {
        case .en: return p.en
        case .de: return p.de
        }
    }

    // Exhaustiver switch: fehlt ein Fall, meldet der Compiler es.
    private static func pair(_ k: L10nKey) -> (en: String, de: String) {
        switch k {
        case .editMenu: return ("Edit", "Bearbeiten")
        case .cut: return ("Cut", "Ausschneiden")
        case .copy: return ("Copy", "Kopieren")
        case .paste: return ("Paste", "Einsetzen")
        case .selectAll: return ("Select All", "Alles auswählen")

        case .msgMicDenied:
            return ("No microphone access – System Settings › Privacy",
                    "Kein Mikrofon-Zugriff – Systemeinstellungen › Datenschutz")
        case .msgMicUnavailable: return ("Microphone unavailable", "Mikrofon nicht verfügbar")
        case .msgNothingHeard: return ("Nothing heard", "Nichts gehört")
        case .msgNoAPIKey:
            return ("No API key – click the Utter icon at the top",
                    "Kein API-Key – klick auf das Utter-Symbol oben")
        case .msgNothingRecognized: return ("Nothing recognized", "Nichts erkannt")
        case .msgSavedHint:
            return ("Saved – hold %@ to start", "Gespeichert – %@ halten und loslegen")
        case .msgLoginFailed:
            return ("Could not set launch at login", "Autostart konnte nicht gesetzt werden")
        case .msgNotPastedAppChanged:
            // Kurz halten: die Leiste ist max. 370 pt breit. Text bleibt über „Letzten Text kopieren“ erreichbar.
            return ("App changed – not pasted (see menu)",
                    "App gewechselt – nicht eingefügt (Menü)")

        case .errParse: return ("Could not read Groq response", "Antwort von Groq nicht lesbar")
        case .errRecordStart: return ("Recording could not start", "Aufnahme konnte nicht starten")
        case .errGeneric: return ("Recognition failed", "Fehler bei der Erkennung")
        case .errInvalidKey: return ("Invalid API key", "API-Key ungültig")
        case .errTooLong: return ("Recording too long", "Aufnahme zu lang")
        case .errRateLimit:
            return ("Groq limit reached – wait a moment", "Groq-Limit erreicht – kurz warten")
        case .errHTTP: return ("Groq error %@", "Groq-Fehler %@")
        case .errOffline: return ("No internet connection", "Keine Internetverbindung")

        // Overlay-Texte kurz halten (Leiste max. 370 pt).
        case .msgSavedOffline: return ("Offline – recording saved", "Offline – Aufnahme gespeichert")
        case .msgSavedBusy: return ("Groq busy – recording saved", "Groq ausgelastet – Aufnahme gespeichert")
        case .msgSavedInvalidKey:
            return ("Invalid API key – recording saved", "API-Key ungültig – Aufnahme gespeichert")
        case .msgPendingReady: return ("Saved recording ready (menu)", "Gespeicherte Aufnahme bereit (Menü)")
        case .msgSaveFailed: return ("Could not save recording", "Aufnahme nicht speicherbar")
        case .msgSomeStillSaved: return ("Some recordings still saved", "Einige Aufnahmen noch gespeichert")
        case .msgModeFailed: return ("AI step failed – raw text pasted", "KI-Schritt fehlgeschlagen – Rohtext")
        case .msgCleanupFailed: return ("Cleanup failed – raw text pasted", "Aufräumen fehlgeschlagen – Rohtext")
        case .msgStillOffline: return ("Still offline", "Noch offline")
        case .msgStillProcessing: return ("Still processing…", "Moment, verarbeite noch …")
        case .menuSendPending: return ("Send saved recordings (%@)", "Gespeicherte Aufnahmen senden (%@)")
        case .menuDeletePending: return ("Delete saved recordings", "Gespeicherte Aufnahmen löschen")
        case .alertDeletePendingTitle:
            return ("Delete saved recordings?", "Gespeicherte Aufnahmen löschen?")
        case .alertDeletePendingText:
            return ("They will be removed from this Mac and cannot be sent anymore.",
                    "Sie werden von diesem Mac entfernt und können nicht mehr gesendet werden.")
        case .alertDelete: return ("Delete", "Löschen")
        case .alertCancel: return ("Cancel", "Abbrechen")

        case .menuHoldToSpeak:
            return ("Utter – hold %@ and speak", "Utter – %@ halten und sprechen")
        case .menuTapHint:
            return ("Tap %@ twice = hands-free · Esc = cancel", "%@ 2× tippen = freihändig · Esc = abbrechen")
        case .menuNoKeyWarning: return ("⚠︎ No Groq API key set", "⚠︎ Kein Groq-API-Key eingetragen")
        case .menuNoAccessWarning:
            return ("⚠︎ Accessibility access missing", "⚠︎ Bedienungshilfen-Zugriff fehlt")

        case .menuCleanup: return ("Clean up text", "Text aufräumen")
        case .cleanupOff: return ("Off", "Aus")
        case .cleanupQuality:
            return ("Quality (best text)", "Qualität (bester Text)")
        case .cleanupVolume:
            return ("Fast (lighter model)", "Schnell (leichteres Modell)")
        case .menuLanguage: return ("Language", "Sprache")
        case .langAuto: return ("Detect automatically", "Automatisch erkennen")
        case .langGerman: return ("German", "Deutsch")
        case .langEnglish: return ("English", "Englisch")
        case .menuKey: return ("Key", "Taste")
        case .menuSounds: return ("Sounds", "Töne")
        case .menuAlwaysShowBar: return ("Always show bar at the bottom", "Leiste unten immer anzeigen")
        case .menuEditDictionary: return ("Edit Dictionary …", "Wörterbuch bearbeiten …")
        case .menuCopyLast: return ("Copy Last Text", "Letzten Text kopieren")
        case .menuOpenAccessibility:
            return ("Open Accessibility Settings …", "Bedienungshilfen-Einstellungen öffnen …")
        case .menuLaunchAtLogin: return ("Launch at Login", "Beim Anmelden starten")
        case .menuQuit: return ("Quit Utter", "Utter beenden")

        case .keyFnHint:
            return ("Tip: set the 🌐 key to “Do Nothing” in Keyboard settings",
                    "Tipp: 🌐-Taste in den Tastatur-Einstellungen auf „Keine Aktion“ stellen")
        case .keyFnTitle: return ("fn / 🌐", "fn / 🌐")
        case .keyRightOptionTitle: return ("Right ⌥ Option", "Rechte ⌥ Wahltaste")
        case .keyRightCommandTitle: return ("Right ⌘ Command", "Rechte ⌘ Befehlstaste")
        case .keyControlOptionTitle: return ("Control + ⌥", "Control + ⌥")
        case .keyFnShort: return ("fn", "fn")
        case .keyRightOptionShort: return ("Right ⌥", "Rechte ⌥")
        case .keyRightCommandShort: return ("Right ⌘", "Rechte ⌘")
        case .keyControlOptionShort: return ("Control + ⌥", "Control + ⌥")

        case .menuSetup: return ("Setup …", "Einrichtung …")
        case .obWindowTitle: return ("Utter Setup", "Utter einrichten")
        case .obKeyTitle: return ("Groq API key", "Groq-API-Key")
        case .obKeyDesc:
            return ("Free key for speech recognition. Click “Get key”, sign in, create a key and paste it here.",
                    "Kostenloser Key für die Spracherkennung. „Key holen“ klicken, anmelden, Key erstellen und hier einfügen.")
        case .obKeySave: return ("Save", "Speichern")
        case .obKeyGet: return ("Get key", "Key holen")
        case .obMicTitle: return ("Microphone", "Mikrofon")
        case .obMicDesc: return ("Utter needs the microphone to hear you.", "Utter braucht das Mikrofon, um dich zu hören.")
        case .obAllow: return ("Allow", "Erlauben")
        case .obOpenSettings: return ("Open Settings", "Einstellungen öffnen")
        case .obAccTitle: return ("Accessibility", "Bedienungshilfen")
        case .obAccDesc:
            return ("Needed to detect the key and to insert text into other apps.",
                    "Nötig, um die Taste zu erkennen und Text in andere Apps einzufügen.")
        case .obKeyChoiceTitle: return ("Push-to-talk key", "Sprechtaste")
        case .obKeyChoiceDesc: return ("Hold it to speak, release to insert.", "Halten zum Sprechen, loslassen zum Einfügen.")
        case .obOpenKeyboard: return ("Open Keyboard Settings", "Tastatur-Einstellungen öffnen")
        case .obDone: return ("Done", "Fertig")
        case .obKeySaveFailed:
            return ("Could not save the key to the Keychain.",
                    "Key konnte nicht im Schlüsselbund gespeichert werden.")

        case .dictionaryHeader:
            return ("""
                # Utter dictionary
                # One term per line. Add names, technical terms and product names here
                # so Utter spells them correctly. Lines starting with # are ignored.
                # Example: Kubernetes
                """, """
                # Utter-Wörterbuch
                # Ein Begriff pro Zeile. Namen, Fachbegriffe und Produktnamen hier eintragen,
                # damit Utter sie richtig schreibt. Zeilen mit # werden ignoriert.
                # Beispiel: Kubernetes
                """)

        // Modi. Leisten-Texte sehr kurz halten (stehen rechts neben der Wellenform).
        case .modePrompt: return ("Prompt", "Prompt")
        case .modeTranslate: return ("→ %@", "→ %@")
        case .menuTranslateTarget: return ("Translate to", "Übersetzen nach")
        case .menuModesHint:
            return ("While recording: ⇧ prompt · %@ translate", "Während der Aufnahme: ⇧ Prompt · %@ übersetzen")
        case .menuModesHintPromptOnly: return ("While recording: ⇧ prompt", "Während der Aufnahme: ⇧ Prompt")
        // Zielsprachen werden in ihrer eigenen Sprache angezeigt (Spec: English, Deutsch, Español, Français, Italiano).
        case .targetEnglish: return ("English", "English")
        case .targetGerman: return ("Deutsch", "Deutsch")
        case .targetSpanish: return ("Español", "Español")
        case .targetFrench: return ("Français", "Français")
        case .targetItalian: return ("Italiano", "Italiano")
        }
    }
}
