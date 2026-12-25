// One line over the field for a while: what did not work, or where something was put. While the link
// to the homelab is broken it says so, for as long as it is.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    required property var store
    readonly property bool cut: root.store.place === "offline" || root.store.place === "away"
    readonly property var note: root.store.note
    visible: root.cut || root.note !== null
    implicitHeight: visible ? Theme.control : 0

    Icon { id: sign; anchors.verticalCenter: parent.verticalCenter; name: root.cut ? "wifi-off" : root.note && root.note.bad ? "circle-alert" : "check"; color: root.cut ? Theme.warning : root.note && root.note.bad ? Theme.error : Theme.textMuted }
    Label {
        anchors { left: sign.right; leftMargin: Theme.space2; right: act.visible ? act.left : parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
        elide: Text.ElideRight
        color: Theme.textMuted
        text: root.store.place === "away" ? "The assistant of this computer does not run. What you type stays."
            : root.cut ? "The homelab does not answer. What you type stays, and it goes on by itself." : root.note ? root.note.text : ""
    }
    Button {
        id: act
        visible: root.store.place === "away" || !root.cut && root.note !== null && root.note.path !== ""
        anchors.right: parent.right
        variant: "quiet"
        text: root.store.place === "away" ? "Start it" : "Open it"
        onClicked: if (root.store.place === "away") root.store.wake(); else Quickshell.execDetached(["xdg-open", root.note.path])
    }
}
