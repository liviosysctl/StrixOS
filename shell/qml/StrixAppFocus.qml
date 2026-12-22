// The keyboard on what can be pressed and is no button: a card, a row of the tree, an appointment.
// It fills it, Tab and the arrows reach it, Return and Space press it, and a ring shows it. The
// mouse stays with the thing itself.
//   Rectangle { TapHandler { onTapped: open() } StrixAppFocus { name: title; onPressed: open() } }
import QtQuick
import Strix

Item {
    id: root

    property string name
    property real radius: Theme.radiusMd
    /// As the controls of StrixUI say it. Only the keyboard gives it the focus
    readonly property bool visualFocus: activeFocus
    signal pressed()
    function click() { root.pressed() }

    anchors.fill: parent
    z: 5
    activeFocusOnTab: true
    Keys.onSpacePressed: root.pressed()
    Accessible.role: Accessible.Button
    Accessible.name: root.name
    Accessible.onPressAction: root.pressed()
    // On the edge and not around it: what scrolls would cut it off
    FocusRing { target: root; anchors.margins: 0; radius: root.radius }
}
