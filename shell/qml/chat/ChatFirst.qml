// A talk that has not begun: with whom, what that one is there for, and the field. No greeting: the
// face, the job and what there is already between the two say more.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

FocusScope {
    id: root

    required property var app
    required property var session
    readonly property var who: root.session.who
    readonly property var first: root.app.store.one(root.who[0] || "glados")
    readonly property var before: root.who.length === 1 ? root.app.store.shownTalks.filter(t => t.who.length === 1 && t.who[0] === root.who[0] && !t.parent).slice(0, Math.max(0, Math.min(5, Math.floor((height - 420) / Theme.control)))) : []

    function toField() { field.take() }
    function type(letters) { field.type(letters) }
    function paste() { field.paste() }

    ChatAct { visible: root.app.narrow; x: Theme.space4; y: Theme.space3; iconName: "message-square"; says: "Chats"; keys: "Ctrl F"; onClicked: root.app.aired = true }
    Column {
        id: all
        anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -Theme.space5 }
        width: Math.min(640, root.width - 2 * Theme.space5)
        spacing: Theme.space5

        Row {
            visible: root.who.length === 1
            spacing: Theme.space5
            StaffMark { id: face; who: root.first.id; size: 116 }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: all.width - face.width - Theme.space5
                spacing: Theme.space1
                Label { width: parent.width; elide: Text.ElideRight; textStyle: "emblem"; text: root.app.store.name(root.first.id) }
                Label { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: ChatProse.size; lineHeight: ChatProse.line; color: Theme.textMuted; text: root.first.job || "" }
            }
        }
        Column {
            visible: root.who.length !== 1
            width: parent.width
            spacing: Theme.space3
            Flow {
                width: parent.width
                spacing: Theme.space2
                Repeater { model: root.who; StaffMark { required property string modelData; who: modelData; size: 64 } }
            }
            Label { width: parent.width; wrapMode: Text.WordWrap; textStyle: "title"; text: root.who.length === 0 ? "Choose who takes part, at the left" : Lists.listed(root.who.map(w => root.app.store.name(w))) }
        }
        ChatField {
            id: field
            width: parent.width
            focus: true
            enabled: root.who.length > 0
            app: root.app
            session: root.session
            listed: true
            hint: root.who.length > 1 ? (root.who.length === 2 ? "Write to both" : "Write to all") + ", or to one with @" : (root.session.secret ? "Write in private to " : "Write to ") + (root.who.length > 0 ? root.app.store.name(root.who[0]).replace(/^(\w+ Core|Turrets)$/, "the $1") : "them")
        }
        // Whether it is remembered is settled before the first word
        Item {
            visible: root.who.length > 0
            width: parent.width
            height: Theme.control
            Switch { id: secret; anchors.verticalCenter: parent.verticalCenter; checked: root.session.secret; text: "Private"; onToggled: root.app.keepSecret(checked) }
            Label { anchors { left: secret.right; leftMargin: Theme.space3; right: watch.visible ? watch.left : parent.right; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; color: Theme.textMuted; text: root.session.secret ? "Nobody remembers it, and the others cannot find it." : "" }
            Button { id: watch; visible: root.app.works(root.session) !== null; anchors { right: parent.right; verticalCenter: parent.verticalCenter } iconName: "monitor"; text: "Watch the work"; onClicked: root.app.toggle({ kind: "screen" }) }
        }
        Column {
            visible: root.before.length > 0
            x: -Theme.space2
            width: parent.width + 2 * Theme.space2
            Repeater {
                model: root.before
                ChatRow { required property var modelData; width: parent.width; plain: true; talk: modelData; onClicked: root.app.open(modelData.id); onMenued: (x, y) => root.app.menuOf(modelData, this, x, y) }
            }
        }
    }
}
