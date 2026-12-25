// A group with nothing in it: what is so, what to do about it, and the button that does it. A row
// like the others: a list that is empty is still a list.
import QtQuick
import Strix

SettingsRow {
    id: root

    property string action
    property bool primary: false
    /// The rows that would stand here: who comes for one of them finds this instead
    property var standsFor: []
    signal triggered()

    Button {
        visible: root.action !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: root.action
        variant: root.primary ? "primary" : "default"
        onClicked: root.triggered()
    }
}
