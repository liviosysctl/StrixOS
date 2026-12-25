// Over a talk: with whom, what it is about, what the one has cost today, and the ways to his memory
// and to the files of the talk.
import QtQuick
import Strix
import qs

Item {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property bool several: store.who.length > 1
    height: 56

    Row {
        id: who
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.space2
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: -Theme.space1
            Repeater { model: root.store.who; StaffMark { required property string modelData; who: modelData; size: 26 } }
        }
        Label { id: name; anchors.verticalCenter: parent.verticalCenter; textStyle: "subtitle"; text: root.several ? root.store.title : Staff.name(root.store.who[0]) }
    }
    Label {
        anchors { left: who.right; leftMargin: Theme.space3; right: acts.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter; verticalCenterOffset: 2 }
        elide: Text.ElideRight
        color: Theme.textMuted
        text: root.several ? root.store.who.map(w => Staff.name(w)).join(", ") : root.store.title
    }
    Row {
        id: acts
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        Label { anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.space2; color: Theme.textMuted; text: root.store.cost + " today" }
        IconButton { id: memory; iconName: "book-open"; Accessible.name: "What he remembers"; ToolTip { text: "What " + name.text + " remembers"; visible: memory.hovered } }
        IconButton { id: files; iconName: "folder"; Accessible.name: "Files of this chat"; ToolTip { text: "Files of this chat"; visible: files.hovered } }
        IconButton { id: more; iconName: "sliders-horizontal"; Accessible.name: "This chat"; ToolTip { text: "Rename, pin, archive, export"; visible: more.hovered } }
    }
}
