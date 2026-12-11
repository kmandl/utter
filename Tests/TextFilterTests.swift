import Foundation

func textFilterTests() {
    run("TextFilter") {
        check(TextFilter.clean("Untertitel im Auftrag des ZDF, 2021") == "", "hallucinationGerman")
        check(TextFilter.clean(" Thank you for watching. ") == "", "hallucinationEnglish")
        check(TextFilter.clean("...") == "", "punctuationOnly")
        check(TextFilter.clean(" Hallo Welt. ") == "Hallo Welt.", "trims")
        check(!TextFilter.plausible(cleaned: String(repeating: "x", count: 200), raw: "kurz"), "plausibleRejectsAnswer")
        check(TextFilter.plausible(cleaned: "Hallo Welt.", raw: "ähm hallo welt"), "plausibleAccepts")
    }
    run("SubtitleCredits") {
        check(TextFilter.clean("Untertitel von Max Beispiel") == "", "creditDropped")
        check(TextFilter.clean("Untertitel von der Redaktion.") == "", "creditVariantDropped")
        check(TextFilter.clean("Die Untertitel von dem Film sind schlecht.") != "", "sentenceKept")
        check(TextFilter.clean("Untertitel von Filmen helfen mir sehr, wenn ich müde bin und leise schaue.") != "",
              "longSentenceKept")
    }
    run("CleanupGuard") {
        // Normal cleanup: allowed
        check(TextFilter.plausible(cleaned: "Wir treffen uns um vier.",
                                   raw: "ähm wir treffen uns um drei nein um vier"), "selfCorrection")
        check(TextFilter.plausible(cleaned: "Kannst du mir die Datei schicken?",
                                   raw: "kannst du mir die datei schicken fragezeichen"), "spokenPunctuation")
        check(TextFilter.plausible(cleaned: "Ich brauche 3 Stück.", raw: "ich brauche drei stück"), "numberAsDigit")
        check(TextFilter.plausible(cleaned: "Wie spät ist es?", raw: "wie spät ist es"), "questionKept")
        check(TextFilter.plausible(cleaned: "Ich nutze Supabase.", raw: "ich nutze super base",
                                   vocabulary: ["Supabase"]), "oneVocabularyFix")
        check(TextFilter.plausible(cleaned: "Frag Mara wegen Supabase und Firebase.",
                                   raw: "frag chorus wegen super base und fire base",
                                   vocabulary: ["Mara", "Supabase", "Firebase"]), "severalVocabularyFixes")
        check(TextFilter.plausible(cleaned: "Wir brauchen 1. Milch, 2. Brot und 3. Eier.",
                                   raw: "wir brauchen erstens milch zweitens brot und drittens eier"), "ordinalList")
        check(TextFilter.plausible(cleaned: "Schick mir eine E-Mail.", raw: "schick mir eine email"), "hyphenJoins")
        check(TextFilter.plausible(cleaned: "Schick mir eine E-Mail.", raw: "schick mir eine e mail"), "spokenSplitJoins")
        check(TextFilter.plausible(cleaned: "Ich habe den Kundentermin verschoben.",
                                   raw: "ich habe den kunden termin verschoben"), "compoundWord")
        check(TextFilter.plausible(cleaned: "Okay.", raw: "okay"), "single")
        // Answer instead of cleanup: rejected → raw text
        check(!TextFilter.plausible(cleaned: "Es ist 15 Uhr.", raw: "wie spät ist es"), "answerInsteadOfQuestion")
        check(!TextFilter.plausible(cleaned: "Wie spät ist es? Es ist gerade fünfzehn Uhr dreißig.",
                                    raw: "wie spät ist es"), "answerAppended")
        let longRaw = "ich wollte dir nur kurz sagen dass das meeting morgen um zehn uhr stattfindet und wir "
            + "danach noch die präsentation für den kunden durchgehen sollten bitte bring die unterlagen mit"
        check(TextFilter.plausible(cleaned: "Ich wollte dir nur kurz sagen, dass das Meeting morgen um 10 Uhr "
            + "stattfindet und wir danach noch die Präsentation für den Kunden durchgehen sollten. "
            + "Bitte bring die Unterlagen mit.", raw: longRaw), "longCleanupAccepted")
        check(!TextFilter.plausible(cleaned: "Ich wollte dir nur kurz sagen, dass das Meeting morgen um 10 Uhr "
            + "stattfindet. Gerne helfe ich dir bei der Vorbereitung der Präsentation.", raw: longRaw),
              "longWithInventedSentenceRejected")
        check(!TextFilter.plausible(cleaned: "Ja.", raw: "sollen wir das meeting auf donnerstag verschieben ja oder nein"),
              "answerReplacesQuestion")
        check(!TextFilter.plausible(cleaned: "Wir treffen uns um 9.", raw: "wir treffen uns um 8"), "changedNumber")
        check(!TextFilter.plausible(cleaned: "Das Meeting ist morgen. Gerne helfe ich bei der Vorbereitung.",
                                    raw: "das meeting ist morgen"), "shortAddition")
        check(!TextFilter.plausible(cleaned: "Ich komme später.",
                                    raw: "ich komme später ähm weil der zug ausgefallen ist und ich auf den nächsten warten muss"),
              "contentDropped")
        check(!TextFilter.plausible(cleaned: "Gerne, hier ist eine Zusammenfassung.", raw: "fass das zusammen"),
              "commandCarriedOut")
        // Prompt/Translate produce new text: length rule only
        check(TextFilter.plausible(cleaned: "Goal: summarize the text.", raw: "fass das zusammen", mode: .prompt),
              "promptMayAddWords")
        check(TextFilter.plausible(cleaned: "See you tomorrow.", raw: "bis morgen", mode: .translate),
              "translateMayChangeWords")
        check(TextFilter.stripWrapper("<transkript>\n„Hallo“\n</transkript>") == "Hallo", "stripWrapper")
        check(CleanupPrompt.system(vocabulary: ["Supabase"]).contains("Supabase"), "promptVocabulary")
    }
}
