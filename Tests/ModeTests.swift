import Foundation

func modeTests() {
    run("ModeTracker") {
        // Only a real tap (press AND release without another key in between) toggles, on release.
        // shiftTapTogglesPrompt: fn held, tap ⇧ → Prompt; tap again → Normal.
        var a = ModeTracker(hotkey: .fn)
        check(a.mode == .normal, "initialNormal")
        check(a.modifiersChanged([.function], recording: true) == nil, "hotkeyAloneNoChange")
        check(a.modifiersChanged([.function, .shift], recording: true) == nil, "shiftPressAloneNoChange")
        check(a.modifiersChanged([.function], recording: true) == .prompt, "shiftTapTogglesPrompt")
        check(a.modifiersChanged([.function, .shift], recording: true) == nil, "shiftPressAgainNoChange")
        check(a.modifiersChanged([.function], recording: true) == .normal, "shiftTapTogglesPromptOff")
        check(a.mode == .normal, "shiftTogglesPromptModeNormal")

        // optionTapTranslate: fn hotkey (hands-free, nothing held), tap ⌥ → Translate.
        var b = ModeTracker(hotkey: .fn)
        check(b.modifiersChanged([.option], recording: true) == nil, "optionPressNoChange")
        check(b.modifiersChanged([], recording: true) == .translate, "optionTapTranslate")
        check(b.mode == .translate, "optionTranslateMode")

        // exclusiveLatestWins: tap ⇧, then tap ⌥ → Translate.
        var c = ModeTracker(hotkey: .fn)
        _ = c.modifiersChanged([.shift], recording: true)
        check(c.modifiersChanged([], recording: true) == .prompt, "exclusiveFirstPrompt")
        _ = c.modifiersChanged([.option], recording: true)
        check(c.modifiersChanged([], recording: true) == .translate, "exclusiveLatestWins")
        check(c.mode == .translate, "exclusiveLatestWinsMode")

        // shiftWithLetterNoToggle: ⇧ + letter (capitalizing) does not toggle.
        var k = ModeTracker(hotkey: .fn)
        check(k.modifiersChanged([.shift], recording: true) == nil, "capitalShiftDown")
        k.keyPressed()
        check(k.modifiersChanged([], recording: true) == nil, "capitalLetterNoToggle")
        check(k.mode == .normal, "capitalLetterModeNormal")
        // After that a real tap counts again.
        _ = k.modifiersChanged([.shift], recording: true)
        check(k.modifiersChanged([], recording: true) == .prompt, "tapAfterCapitalCounts")

        // optionWithKeyNoToggle: ⌥ + key (e.g. @ on a German keyboard) does not toggle.
        var o = ModeTracker(hotkey: .fn)
        _ = o.modifiersChanged([.option], recording: true)
        o.keyPressed()
        check(o.modifiersChanged([], recording: true) == nil, "optionCharacterNoToggle")
        check(o.mode == .normal, "optionCharacterModeNormal")

        // comboNoToggle: ⇧ held, then ⌥ added (combination) → neither toggles.
        var m = ModeTracker(hotkey: .fn)
        _ = m.modifiersChanged([.shift], recording: true)
        check(m.modifiersChanged([.shift, .option], recording: true) == nil, "comboSecondPress")
        check(m.modifiersChanged([.option], recording: true) == nil, "comboShiftReleaseNoToggle")
        check(m.modifiersChanged([], recording: true) == nil, "comboOptionReleaseNoToggle")
        check(m.mode == .normal, "comboModeNormal")
        // ⌘ added while ⇧ is held (shortcut without a letter) → likewise no tap.
        _ = m.modifiersChanged([.shift], recording: true)
        _ = m.modifiersChanged([.shift, .command], recording: true)
        _ = m.modifiersChanged([.command], recording: true)
        check(m.modifiersChanged([], recording: true) == nil && m.mode == .normal, "comboCommandNoToggle")

        // modifierBeforeRecordingIgnored: ⇧ pressed before recording, released during it → no tap.
        var d = ModeTracker(hotkey: .fn)
        check(d.modifiersChanged([.shift], recording: false) == nil, "modifierBeforeRecordingIgnored")
        d.reset()
        check(d.modifiersChanged([.shift], recording: true) == nil, "modifierBeforeRecordingStillHeld")
        check(d.modifiersChanged([.shift, .function], recording: true) == nil, "modifierBeforeRecordingHotkeyEvent")
        check(d.modifiersChanged([.function], recording: true) == nil, "modifierBeforeRecordingReleaseNoToggle")
        check(d.mode == .normal, "modifierBeforeRecordingModeNormal")

        // pressDuringReleaseAfter: pressed during recording, released after it ended → nothing.
        var r = ModeTracker(hotkey: .fn)
        _ = r.modifiersChanged([.shift], recording: true)
        check(r.modifiersChanged([], recording: false) == nil && r.mode == .normal, "releaseAfterRecordingIgnored")

        // holdingDoesNotRetoggle: same state several times → no toggling until release, then once.
        var e = ModeTracker(hotkey: .fn)
        check(e.modifiersChanged([.shift], recording: true) == nil, "holdingFirst")
        check(e.modifiersChanged([.shift], recording: true) == nil, "holdingDoesNotRetoggle")
        check(e.modifiersChanged([], recording: true) == .prompt, "holdingThenReleaseToggles")
        check(e.modifiersChanged([], recording: true) == nil && e.mode == .prompt, "holdingKeepsMode")

        // resetToNormal (also resets a half tap)
        var f = ModeTracker(hotkey: .fn)
        _ = f.modifiersChanged([.option], recording: true)
        _ = f.modifiersChanged([], recording: true)
        f.reset()
        check(f.mode == .normal, "resetToNormal")
        _ = f.modifiersChanged([.shift], recording: true)
        f.reset()
        check(f.modifiersChanged([], recording: true) == nil, "resetClearsPendingTap")

        // translateModifierMapping
        check(ModeTracker.translateModifier(for: .fn) == .option, "translateModifierFn")
        check(ModeTracker.translateModifier(for: .rightCommand) == .option, "translateModifierRightCommand")
        check(ModeTracker.translateModifier(for: .rightOption) == .control, "translateModifierRightOption")
        check(ModeTracker.translateModifier(for: .controlOption) == [], "translateModifierControlOption")

        // Right ⌥ as talk key (held): ⌥ itself toggles nothing, tapping ⌃ translates.
        var g = ModeTracker(hotkey: .rightOption)
        check(g.modifiersChanged([.option, .rightOption], recording: false) == nil, "rightOptionHotkeyPress")
        check(g.modifiersChanged([.option, .rightOption, .control], recording: true) == nil, "rightOptionControlDown")
        check(g.modifiersChanged([.option, .rightOption], recording: true) == .translate, "rightOptionControlTranslates")
        // Hands-free: tapping the talk key again (to finish) toggles no mode.
        var g2 = ModeTracker(hotkey: .rightOption)
        _ = g2.modifiersChanged([.option, .rightOption], recording: true)
        check(g2.modifiersChanged([], recording: true) == nil && g2.mode == .normal, "rightOptionHotkeyTapNoToggle")

        // Control + ⌥ held: no Translate, only ⇧.
        var h = ModeTracker(hotkey: .controlOption)
        check(h.modifiersChanged([.control, .option], recording: false) == nil, "controlOptionHotkeyPress")
        check(h.modifiersChanged([.control, .option, .shift], recording: true) == nil, "controlOptionShiftDown")
        check(h.modifiersChanged([.control, .option], recording: true) == .prompt, "controlOptionShiftPrompt")
        var h2 = ModeTracker(hotkey: .controlOption)
        _ = h2.modifiersChanged([.control], recording: true)
        check(h2.modifiersChanged([], recording: true) == nil, "controlOptionNoTranslate")
        check(Mods.shift.rawValue == 64, "shiftBit")
    }
}
