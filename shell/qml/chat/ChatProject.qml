// A project: what its staff are told, its files and its chats. It is a folder in the repository
// Projects on Forgejo, so everything here is a plain file there.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

FocusScope {
    id: root

    required property var app
    required property var session
    readonly property var store: root.app.store
    readonly property string key: root.app.project
    /// The project with its files, as the service gives it
    property var project: null
    property string trouble: ""
    readonly property var talks: Lists.ordered(root.store.shownTalks.filter(t => t.project === root.key))
    readonly property bool two: width > 760
    property bool peopling: false

    function toField() { field.take() }
    function type(letters) { field.type(letters) }
    function paste() { field.paste() }
    onKeyChanged: root.load()
    Component.onCompleted: root.load()
    ChatCall { id: line; store: root.store }
    function load() {
        const key = root.key
        root.trouble = ""
        if (!root.project || root.project.id !== key) root.project = null
        line.ask("project", { id: key }, r => {
            if (root.key !== key) return
            root.project = r
            if (root.session.talk === "" && (r.staff || []).length > 0) root.session.who = r.staff.slice(0, 1)
        }, why => root.trouble = why)
    }
    function put(patch) {
        const was = root.project, store = root.store
        root.project = Object.assign({}, was, patch)
        store.link.ask("project_put", Object.assign({ id: root.key }, patch), () => store.read("projects"), why => { store.complain(why); if (root) root.project = was })
    }
    function toggleOne(id) { const s = root.project.staff || []; root.put({ staff: s.indexOf(id) >= 0 ? s.filter(w => w !== id) : s.concat([id]) }) }

    ChatWait { anchors.fill: parent; visible: root.project === null; trouble: root.trouble; text: "The project is being read"; onAgain: root.load() }
    Flickable {
        id: flick
        visible: root.project !== null
        anchors.fill: parent
        contentHeight: all.implicitHeight + Theme.space7
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: all
            readonly property real air: root.width > 700 ? Theme.space7 : Theme.space5
            x: Math.max(air, (flick.width - width) / 2)
            y: Theme.space5
            width: Math.min(1040, flick.width - 2 * air)
            spacing: Theme.space5

            Item {
                width: parent.width
                height: 48
                ChatAct { id: way; visible: root.app.narrow; anchors.verticalCenter: parent.verticalCenter; iconName: "message-square"; says: "Chats"; keys: "Ctrl F"; onClicked: root.app.aired = true }
                Label { anchors { left: way.visible ? way.right : parent.left; right: people.left; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; textStyle: "title-lg"; font.pixelSize: 38; lineHeight: 46; text: root.project ? root.project.name : "" }
                Row {
                    id: people
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Theme.space1
                    Repeater { model: root.project ? root.project.staff || [] : []; StaffMark { required property string modelData; who: modelData; size: 30 } }
                    ChatAct { iconName: root.peopling ? "check" : "pencil"; says: root.peopling ? "Keep these" : "Who works on it"; onClicked: root.peopling = !root.peopling }
                }
            }
            ChatFaces { plain: true; visible: root.peopling; width: Math.min(parent.width, 280); staff: root.store.staff; chosen: root.project ? root.project.staff || [] : []; onChose: id => root.toggleOne(id) }
            ChatField { id: field; width: parent.width; focus: true; app: root.app; session: root.session; listed: true; hint: "Begin a chat in this project"; onSaid: root.app.view = "talk" }

            Grid {
                width: parent.width
                columns: root.two ? 2 : 1
                columnSpacing: Theme.space7
                rowSpacing: Theme.space5
                readonly property real share: root.two ? (width - columnSpacing) * 0.54 : width
                Column {
                    id: chats
                    width: parent.share
                    ChatTitle { width: parent.width; text: "Chats" }
                    Repeater {
                        model: root.talks
                        ChatRow { required property var modelData; x: -Theme.space2; width: chats.width + 2 * Theme.space2; talk: modelData; onClicked: root.app.open(modelData.id); onMenued: (x, y) => root.app.menuOf(modelData, this, x, y) }
                    }
                    Label { visible: root.talks.length === 0; height: Theme.control; color: Theme.textMuted; text: "Nothing was said here yet." }
                }
                Column {
                    id: right
                    width: root.two ? parent.width - parent.share - parent.columnSpacing : parent.width
                    spacing: Theme.space5
                    ChatTold { width: parent.width; text: root.project ? root.project.instructions || "" : ""; onKept: words => root.put({ instructions: words }) }
                    ChatPapers { width: parent.width; app: root.app; project: root.project; onChanged: root.load() }
                }
            }
        }
    }
}
