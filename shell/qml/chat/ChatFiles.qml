// The files of a talk, as they came up in it: what Livio sent and what was made for him.
import QtQuick
import Strix
import ".."

ChatPanel {
    id: root

    required property var session
    property var files: []
    title: "Files of this chat"
    function gather() {
        const out = {}
        for (let i = 0; i < root.session.turns.count; i++) for (const f of root.session.turns.get(i).message.files) out[f.id] = f
        root.files = Object.values(out).reverse()
    }
    onSessionChanged: root.gather()
    Component.onCompleted: root.gather()
    Connections { target: root.session.turns; function onCountChanged() { root.gather() } }
    Connections { target: root.session; function onBusyChanged() { root.gather() } }

    ListView {
        id: list
        // Room at the sides and above for the ring around what has the focus
        readonly property int ring: Theme.space1
        anchors { fill: parent; topMargin: -list.ring; rightMargin: root.inset - list.ring; leftMargin: -Theme.space2 - list.ring }
        leftMargin: list.ring
        contentX: -list.ring
        topMargin: list.ring
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.files
        delegate: ChatFileLine { required property var modelData; width: ListView.view.width - 2 * list.ring; file: modelData; onClicked: root.app.show(modelData) }
        Label { visible: root.files.length === 0; x: Theme.space2; width: parent.width - 2 * x; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "No files yet. Drop one on the chat, or press the plus in the field." }
    }
}
