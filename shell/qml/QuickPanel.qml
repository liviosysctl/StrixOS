// The frame of a quick panel: what hangs from a plate of the top bar or grows out of the dock when
// one of their buttons is clicked (Panel in StrixUI). The plate goes on downwards, so the panel
// has no title: first the one reading, large, with a line that says what it is, beside it at most
// one control (`aside`, usually the switch), under it the rows, one step of the grid inside.
// The panels themselves are WifiPanel, BluetoothPanel, PhonePanel, SoundPanel, PowerPanel,
// SessionPanel and UpdatePanel.
import QtQuick
import Strix

Panel {
    id: root

    /// Opens a page of Settings and closes the panel
    signal settings(string page)

    joins: "none"
    implicitWidth: 300
    width: implicitWidth
    height: implicitHeight
}
