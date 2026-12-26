// While something is read: its rows stand there at once and one light runs over them. What comes within a
// blink needs no light, so the place is only kept at first.
//   SettingsWait { visible: page.list === null; width: parent.width; text: "Reading the versions" }
import QtQuick
import Strix

Item {
    id: root

    /// What is read, over the rows and for a screen reader
    property string text
    property alias rows: light.rows
    property alias row: light.row
    property alias detail: light.detail

    implicitWidth: 480
    implicitHeight: light.y + light.height
    onVisibleChanged: if (visible) late.restart(); else late.stop()
    Component.onCompleted: if (visible) late.restart()

    // look: duration because it is no motion but how long somebody waits without noticing
    Timer { id: late; interval: 150 }
    readonly property bool shown: visible && !late.running
    opacity: shown ? 1 : 0
    Behavior on opacity { enabled: root.shown; NumberAnimation { duration: Theme.durBase } }

    Accessible.role: Accessible.StaticText
    Accessible.name: root.text
    Label { id: said; visible: text !== ""; text: root.text; textStyle: "caption"; color: Theme.textMuted }
    Sweep { id: light; visible: root.shown; y: said.visible ? said.height + Theme.space1 : 0; width: root.width; rows: 3; Accessible.ignored: true }
}
