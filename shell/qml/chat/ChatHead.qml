// Over a talk: with whom, what it is about, what the one has cost today, and the ways to what it
// remembers and to the files of the talk. Where there is little room the cost goes first, then the
// title.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

Item {
    id: root

    required property var app
    required property var session
    readonly property bool several: root.session.several
    readonly property string first: root.session.who[0] || "glados"
    readonly property var one: root.app.store.one(root.first)
    property bool renaming: false
    height: 56

    function rename() { root.renaming = true; name.text = root.session.title; name.field.forceActiveFocus(); name.field.selectAll() }
    function renamed(keep) {
        const title = name.text.trim()
        root.renaming = false
        if (keep && title !== "" && title !== root.session.title) root.app.store.change(root.session.talk, { title: title })
        root.app.toField()
    }

    Row {
        id: who
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.space2
        ChatAct { visible: root.app.narrow; anchors.verticalCenter: parent.verticalCenter; iconName: "message-square"; says: "Chats"; keys: "Ctrl F"; onClicked: root.app.aired = true }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: -Theme.space1
            Repeater { model: root.session.who.slice(0, 5); StaffMark { required property string modelData; who: modelData; size: 26 } }
        }
        Label {
            id: called
            visible: !(root.renaming && root.several)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width - acts.width - x - Theme.space3)
            elide: Text.ElideRight
            textStyle: "subtitle"
            text: root.several ? root.session.title || Lists.listed(root.session.who.map(w => root.app.store.name(w))) : root.app.store.name(root.first)
        }
    }
    /// What is left between the name and the symbols
    readonly property real room: acts.x - who.x - who.width - 2 * Theme.space3
    Row {
        id: about
        visible: !root.renaming && root.room > 72
        anchors { left: who.right; leftMargin: Theme.space3; verticalCenter: parent.verticalCenter; verticalCenterOffset: 2 }
        spacing: Theme.space3
        Row {
            id: secret
            visible: root.session.secret
            spacing: Theme.space1
            Icon { anchors.verticalCenter: parent.verticalCenter; size: 14; name: "lock"; color: Theme.text }
            Label { text: "Private"; textStyle: "label" }
        }
        Label {
            // The faces say it too: names that do not fit are left out, a title is only cut short
            visible: !root.several || implicitWidth <= root.room
            width: Math.min(implicitWidth, root.room - (secret.visible ? secret.width + Theme.space3 : 0))
            elide: Text.ElideRight
            color: Theme.textMuted
            text: root.several ? (root.session.title === "" ? "" : root.session.who.map(w => root.app.store.name(w)).join(", ")) : root.session.title
            TapHandler { onDoubleTapped: root.rename() }
        }
    }
    TextField {
        id: name
        visible: root.renaming
        anchors { left: root.several ? parent.left : who.right; leftMargin: Theme.space3; right: acts.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
        field.Accessible.name: "Title of the chat"
        onAccepted: root.renamed(true)
        Keys.onEscapePressed: root.renamed(false)
    }
    Row {
        id: acts
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        Button {
            visible: !root.several && root.width > 520 && root.one.cost > 0
            variant: "quiet"
            leftPadding: Theme.space2
            rightPadding: Theme.space2
            text: Lists.francs(root.one.cost) + " today"
            onClicked: root.app.toggle({ kind: "one", who: root.first, part: 2 })
        }
        ChatAct { iconName: "book-open"; says: root.several ? "What they remember" : "What " + called.text + " remembers"; keys: "Ctrl I"; checked: root.app.besideKind === "one"; onClicked: root.app.toggle({ kind: "one", who: root.first, part: 0 }) }
        ChatAct { visible: root.app.works(root.session) !== null; iconName: "monitor"; says: "Watch the screen"; checked: root.app.besideKind === "screen"; onClicked: root.app.toggle({ kind: "screen" }) }
        ChatAct { iconName: "folder"; says: "Files of this chat"; keys: "Ctrl L"; enabled: root.session.talk !== ""; checked: root.app.besideKind === "files"; onClicked: root.app.toggle({ kind: "files" }) }
        ChatAct { id: more; iconName: "sliders-horizontal"; says: "Rename, pin, archive, export"; open: root.app.window !== null && root.app.window.menu.visible; enabled: root.session.talk !== ""; onClicked: root.app.menu(root.session.talk, more, 0, more.height) }
    }
}
