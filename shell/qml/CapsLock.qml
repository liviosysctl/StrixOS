// Whether Caps Lock is on, for the fields of a password, which show no letter. Neither Qt nor
// Quickshell tells it, but the keys do: a capital without Shift, or a small letter with it. So it is
// known from the first letter on, and from then with the key itself; nothing is asked and no letter
// is kept.
//   CapsLock { id: caps }
//   Connections { target: field.field.Keys; function onPressed(event) { caps.hear(event) } }
import QtQuick

QtObject {
    id: root

    property bool on: false
    /// A letter has told it. Before that the key alone says nothing
    property bool known: false

    /// It may have been pressed where nobody listened
    function forget() {
        root.on = false
        root.known = false
    }

    function hear(event) {
        if (event.key === Qt.Key_CapsLock) {
            if (root.known && !event.isAutoRepeat) root.on = !root.on
            return
        }
        const letter = event.text
        if (letter.length !== 1 || letter.toUpperCase().length !== 1 || letter.toUpperCase() === letter.toLowerCase()) return
        const capital = letter === letter.toUpperCase()
        root.on = capital !== !!(event.modifiers & Qt.ShiftModifier)
        root.known = true
    }
}
