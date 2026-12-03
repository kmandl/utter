import Foundation

func textFilterTests() {
    run("TextFilter") {
        check(TextFilter.clean("Untertitel im Auftrag des ZDF, 2021") == "", "hallucinationGerman")
        check(TextFilter.clean(" Thank you for watching. ") == "", "hallucinationEnglish")
        check(TextFilter.clean("...") == "", "punctuationOnly")
        check(TextFilter.clean(" Hallo Welt. ") == "Hallo Welt.", "trims")
        check(!TextFilter.plausible(cleaned: String(repeating: "x", count: 200), raw: "kurz"), "plausibleRejectsAnswer")
        check(TextFilter.plausible(cleaned: "Hallo Welt.", raw: "ähm hallo welt"), "plausibleAccepts")
        check(TextFilter.stripWrapper("<transkript>\n„Hallo“\n</transkript>") == "Hallo", "stripWrapper")
        check(CleanupPrompt.system(appName: "Terminal", vocabulary: ["Supabase"]).contains("Supabase"), "promptVocabulary")
    }
}
