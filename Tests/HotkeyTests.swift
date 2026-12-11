import Foundation

func hotkeyTests() {
    run("Hotkey") {
        check(Hotkey.fn.isDown(keyCode: 63, mods: [.function]) == true, "fnDown")
        check(Hotkey.fn.isDown(keyCode: 63, mods: []) == false, "fnUp")
        check(Hotkey.fn.isDown(keyCode: 61, mods: [.option]) == nil, "fnIgnoresOtherKey")
        check(Hotkey.rightOption.isDown(keyCode: 58, mods: [.option]) == nil, "leftOptionIgnored")
        check(Hotkey.rightOption.isDown(keyCode: 61, mods: [.option]) == false, "rightOptionReleasedLeftHeld")
        check(Hotkey.rightOption.isDown(keyCode: 61, mods: []) == false, "rightOptionUp")
        check(Hotkey.rightCommand.isDown(keyCode: 54, mods: [.command]) == false, "rightCommandReleasedLeftHeld")
        check(Hotkey.rightOption.isDown(keyCode: 61, mods: [.option, .rightOption]) == true, "rightOptionDown")
        check(Hotkey.rightCommand.isDown(keyCode: 54, mods: [.command, .rightCommand]) == true, "rightCommandDown")
        check(Hotkey.rightCommand.isDown(keyCode: 54, mods: []) == false, "rightCommandUp")
        check(Hotkey.rightCommand.isDown(keyCode: 55, mods: [.command, .rightCommand]) == nil, "leftCommandIgnored")
        check(Hotkey.controlOption.isDown(keyCode: 59, mods: [.control, .option]) == true, "controlOptionBoth")
        check(Hotkey.controlOption.isDown(keyCode: 59, mods: [.control]) == false, "controlOptionOne")
        check(Hotkey(rawValue: "rightOption") == .rightOption, "rawValueRoundTrip")
        check(Hotkey(rawValue: "bogus") == nil, "rawValueUnknown")
        check(Hotkey.allCases.count == 4, "allCases")
        check(Mods.rightOption != Mods.option && Mods.rightCommand != Mods.command, "modsDistinct")
    }
}
