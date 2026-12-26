// Forgets or removes what its row stands for: round at rest, and under the pointer or with the keyboard on
// it wide, red and with its word. What it asks before it does it is the matter of the page.
//   SettingsRow { title: net.name; SettingsBin { text: "Forget"; what: net.name; onClicked: root.forget() } }
import QtQuick
import Strix

Item {
    id: root

    property string text: "Remove"
    /// What goes, for a screen reader
    property string what
    /// By how much it is wider than at rest (SettingsRow)
    readonly property real grown: bin.width - bin.height
    signal clicked()

    // As high as the other controls of a row, which keeps its height: the button reaches a little further
    implicitWidth: bin.width
    implicitHeight: Theme.control
    BinButton {
        id: bin
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: Theme.control + Theme.space2
        text: root.text
        Accessible.name: root.text + " " + root.what
        Keys.onReturnPressed: root.clicked()
        onClicked: root.clicked()
    }
}
