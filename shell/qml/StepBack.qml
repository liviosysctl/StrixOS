// A step inside a surface that Escape goes back from before the surface closes: a menu inside a
// menu, a question under a row, a text typed into a field. The newest one goes first (Front).
//   StepBack { when: input.text !== ""; onTaken: input.text = "" }
// It stands anywhere in the window of the surface.
import QtQuick
import Quickshell

Item {
    id: root

    /// The step is open
    required property bool when
    /// Go back from it
    signal taken()

    readonly property var window: QsWindow.window

    visible: false
    onWhenChanged: Front.step(root, root.when)
    Component.onCompleted: if (root.when) Front.step(root, true)
    Component.onDestruction: Front.step(root, false)
}
