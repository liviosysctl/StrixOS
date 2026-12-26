// The body of a quick panel: what hangs from the bar or stands over the dock when one of their buttons
// is clicked (Panel in StrixUI). Under the bar it is one piece with it (Hang), over the dock a plate of
// its own. It has no title: first the one reading, large, with a line that says what it is, beside it
// at most one control (`aside`, usually the switch), under it the rows, one step of the grid inside.
// The panels themselves are WifiPanel, BluetoothPanel, PhonePanel, SoundPanel, PowerPanel,
// SessionPanel and UpdatePanel.
import QtQuick
import Strix

Panel {
    id: root

    /// The window it hangs in under the bar, with the `place` the bar gave it; null for a plate of its own
    property var under: null
    /// Opens a page of Settings and closes the panel
    signal settings(string page)

    joins: "none"
    elevation: root.under ? "none" : "panel"
    implicitWidth: 300
    width: implicitWidth
    height: implicitHeight

    content: Loader {
        active: root.under !== null
        anchors.fill: parent
        z: -1
        sourceComponent: Hang { at: root.under.place; from: root.under; radius: root.radius; slide: root.under.slide }
    }
}
