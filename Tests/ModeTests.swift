import Foundation

func modeTests() {
    run("ModeTracker") {
        // shiftTogglesPrompt: ⇧ drücken → Prompt; loslassen; erneut drücken → Normal.
        var a = ModeTracker(hotkey: .fn)
        check(a.mode == .normal, "initialNormal")
        check(a.modifiersChanged([.function], recording: true) == nil, "hotkeyAloneNoChange")
        check(a.modifiersChanged([.function, .shift], recording: true) == .prompt, "shiftTogglesPrompt")
        check(a.modifiersChanged([.function], recording: true) == nil, "shiftReleaseNoChange")
        check(a.modifiersChanged([.function, .shift], recording: true) == .normal, "shiftTogglesPromptOff")
        check(a.mode == .normal, "shiftTogglesPromptModeNormal")

        // optionTranslate: fn-Hotkey, ⌥ → Übersetzen.
        var b = ModeTracker(hotkey: .fn)
        check(b.modifiersChanged([.option], recording: true) == .translate, "optionTranslate")
        check(b.mode == .translate, "optionTranslateMode")

        // exclusiveLatestWins: ⇧ dann ⌥ → Übersetzen.
        var c = ModeTracker(hotkey: .fn)
        check(c.modifiersChanged([.shift], recording: true) == .prompt, "exclusiveFirstPrompt")
        check(c.modifiersChanged([.shift, .option], recording: true) == .translate, "exclusiveLatestWins")
        check(c.mode == .translate, "exclusiveLatestWinsMode")

        // modifierBeforeRecordingIgnored: ⇧ vor der Aufnahme gehalten zählt nicht.
        var d = ModeTracker(hotkey: .fn)
        check(d.modifiersChanged([.shift], recording: false) == nil, "modifierBeforeRecordingIgnored")
        d.reset()
        check(d.modifiersChanged([.shift], recording: true) == nil, "modifierBeforeRecordingStillHeld")
        check(d.mode == .normal, "modifierBeforeRecordingModeNormal")
        check(d.modifiersChanged([.shift, .function], recording: true) == nil, "modifierBeforeRecordingHotkeyEvent")

        // holdingDoesNotRetoggle: gleicher Zustand zweimal → zweiter Aufruf nil.
        var e = ModeTracker(hotkey: .fn)
        check(e.modifiersChanged([.shift], recording: true) == .prompt, "holdingFirst")
        check(e.modifiersChanged([.shift], recording: true) == nil, "holdingDoesNotRetoggle")
        check(e.mode == .prompt, "holdingKeepsMode")

        // resetToNormal
        var f = ModeTracker(hotkey: .fn)
        _ = f.modifiersChanged([.option], recording: true)
        f.reset()
        check(f.mode == .normal, "resetToNormal")

        // translateModifierMapping
        check(ModeTracker.translateModifier(for: .fn) == .option, "translateModifierFn")
        check(ModeTracker.translateModifier(for: .rightCommand) == .option, "translateModifierRightCommand")
        check(ModeTracker.translateModifier(for: .rightOption) == .control, "translateModifierRightOption")
        check(ModeTracker.translateModifier(for: .controlOption) == [], "translateModifierControlOption")

        // Rechte ⌥ als Sprechtaste: ⌥ selbst schaltet nichts, ⌃ übersetzt.
        var g = ModeTracker(hotkey: .rightOption)
        check(g.modifiersChanged([.option, .rightOption], recording: true) == nil, "rightOptionHotkeyNoToggle")
        check(g.modifiersChanged([.option, .rightOption, .control], recording: true) == .translate, "rightOptionControlTranslates")

        // Control + ⌥: kein Übersetzen, nur ⇧.
        var h = ModeTracker(hotkey: .controlOption)
        check(h.modifiersChanged([.control, .option], recording: true) == nil, "controlOptionNoTranslate")
        check(h.modifiersChanged([.control, .option, .shift], recording: true) == .prompt, "controlOptionShiftPrompt")
        check(Mods.shift.rawValue == 64, "shiftBit")
    }
}
