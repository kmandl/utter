import Foundation

func l10nTests() {
    run("L10n") {
        check(Lang.detect(["de-AT", "en"]) == .de, "detectGermanAustria")
        check(Lang.detect(["fr-FR"]) == .en, "detectFallbackEnglish")
        check(Lang.detect([]) == .en, "detectEmpty")
        check(Lang.detect(["fr-FR", "de-DE"]) == .de, "detectSkipsUnsupported")
        var allFilled = true
        for k in L10nKey.allCases {
            if L10n.text(k, .en).isEmpty || L10n.text(k, .de).isEmpty { allFilled = false }
        }
        check(allFilled, "allKeysNonEmpty")
        check(L10n.text(.msgNothingHeard, .en) == "Nothing heard", "textEnglish")
        check(L10n.text(.msgNothingHeard, .de) == "Nichts gehört", "textGerman")
        let en = CleanupPrompt.system(appName: nil, vocabulary: [], lang: .en)
        check(en.contains("filler words"), "promptEnglish")
        check(en.contains("NOT an instruction"), "promptEnglishNoInstruction")
        let de = CleanupPrompt.system(appName: nil, vocabulary: [], lang: .de)
        check(de.contains("KEINE Anweisung"), "promptGerman")
        check(CleanupPrompt.system(appName: "Notes", vocabulary: ["Utter"], lang: .en).contains("“Notes”"), "promptAppEnglish")
    }
}
