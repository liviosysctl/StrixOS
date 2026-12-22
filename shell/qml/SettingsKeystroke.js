// The keys of a key press, as the cheat sheet writes them ("Super Shift K"): what Hyprland matches,
// the key as it is without Shift. "" for a lone modifier, null for a key it cannot be told by.

function modifiers(event) {
    const mods = []
    if (event.modifiers & Qt.MetaModifier) mods.push("Super")
    if (event.modifiers & Qt.ShiftModifier) mods.push("Shift")
    if (event.modifiers & Qt.ControlModifier) mods.push("Ctrl")
    if (event.modifiers & Qt.AltModifier) mods.push("Alt")
    return mods
}

function read(event) {
    const named = {
        [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return", [Qt.Key_Space]: "Space", [Qt.Key_Tab]: "Tab",
        [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down",
        [Qt.Key_Print]: "Print", [Qt.Key_Equal]: "=", [Qt.Key_Minus]: "-",
        // The signs and letters a keyboard has keys of their own for, and the keys over the arrows
        [Qt.Key_Period]: ".", [Qt.Key_Comma]: ",", [Qt.Key_Slash]: "/", [Qt.Key_Semicolon]: ";", [Qt.Key_Apostrophe]: "'",
        [Qt.Key_BracketLeft]: "[", [Qt.Key_BracketRight]: "]", [Qt.Key_Backslash]: "\\", [Qt.Key_QuoteLeft]: "`",
        [Qt.Key_Less]: "<", [Qt.Key_Dollar]: "$", [Qt.Key_section]: "§",
        [Qt.Key_Adiaeresis]: "Ä", [Qt.Key_Odiaeresis]: "Ö", [Qt.Key_Udiaeresis]: "Ü",
        [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert", [Qt.Key_Home]: "Home", [Qt.Key_End]: "End",
        [Qt.Key_PageUp]: "PageUp", [Qt.Key_PageDown]: "PageDown"
    }
    // The number block by the place of each key (its keycode): Num Lock changes what it types
    const pad = {
        106: "Num/", 63: "Num*", 82: "Num-", 86: "Num+", 91: "Num.", 104: "NumEnter",
        90: "Num0", 87: "Num1", 88: "Num2", 89: "Num3", 83: "Num4", 84: "Num5", 85: "Num6",
        79: "Num7", 80: "Num8", 81: "Num9"
    }
    const shift = (event.modifiers & Qt.ShiftModifier) !== 0
    let key = ""
    if (event.modifiers & Qt.KeypadModifier) {
        key = pad[event.nativeScanCode] || ""
    } else if (shift && event.nativeScanCode >= 10 && event.nativeScanCode <= 19) {
        // With Shift the row of digits types signs (/ is Shift 7 on a Swiss keyboard), but Hyprland
        // goes by the digit
        key = String((event.nativeScanCode - 9) % 10)
    } else {
        key = named[event.key] || ""
        // A sign typed with Shift sits on another key, which this cannot tell
        if (shift && key.length === 1 && "§$<-=.,/;'[]\\`".indexOf(key) >= 0) return null
    }
    if (!key && event.key >= Qt.Key_A && event.key <= Qt.Key_Z) key = String.fromCharCode(event.key)
    if (!key && event.key >= Qt.Key_0 && event.key <= Qt.Key_9) key = String.fromCharCode(event.key)
    if (!key && event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12) key = "F" + (event.key - Qt.Key_F1 + 1)
    if (!key) {
        const lone = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Meta, Qt.Key_Alt, Qt.Key_AltGr,
            Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock]
        return lone.indexOf(event.key) >= 0 ? "" : null
    }
    return modifiers(event).concat([key]).join(" ")
}
