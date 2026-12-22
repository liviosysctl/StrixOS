// A step inside a surface that Escape goes back from before the surface closes: a menu inside a
// menu, a question under a row, a text typed into a field. The newest one goes first (Front).
//   StepBack { when: root.asking; onTaken: root.asking = false }
//   StepBack { field: input.field }
// It stands anywhere in the window of the surface.
import QtQuick
import Quickshell

Item {
    id: root

    /// A text field: what is typed in it is the step, and going back empties it. Ctrl Z brings the
    /// text back, as if it had been deleted by hand
    property Item field: null
    /// The step is open
    property bool when: root.field !== null && root.field.visible && root.field.text !== ""
    /// Go back from it
    signal taken()

    function take() {
        if (root.field) {
            // The cursor moves first: without that the field takes the typing and the deleting for
            // one step, and undoing both leaves it as empty as it is
            root.field.cursorPosition = root.field.cursorPosition === 0 ? root.field.text.length : 0
            root.field.remove(0, root.field.text.length)
        }
        root.taken()
    }

    readonly property var window: QsWindow.window

    visible: false
    onWhenChanged: Front.step(root, root.when)
    Component.onCompleted: if (root.when) Front.step(root, true)
    Component.onDestruction: Front.step(root, false)
}
