// A file beside the talk: what it says, its versions, what changed in this one. It can be typed into,
// and a passage in it is marked for a remark like one in an answer.
import QtQuick
import Quickshell
import Strix
import ".."
import "ChatLists.js" as Lists

ChatPanel {
    id: root

    /// { id, name, version } of a talk, or { project, name }
    required property var file
    readonly property var store: root.app.store
    readonly property bool inProject: !!root.file.project
    readonly property bool markdown: /\.(md|markdown)$/i.test(root.file.name) || root.file.type === "text/markdown"
    readonly property bool picture: /\.(png|jpe?g|webp|gif|svg|avif)$/i.test(root.file.name) || /^image\//.test(root.file.type || "")

    /// { path, text }: what there is of the version that is shown
    property var held: null
    property string trouble: ""
    /// [{ version, who, at, note }], oldest first
    property var versions: []
    property int version: 0
    readonly property var about: root.versions.find(v => v.version === root.version) || null
    readonly property bool newest: root.versions.length === 0 || root.version === root.versions[root.versions.length - 1].version
    readonly property bool text: root.held !== null && typeof root.held.text === "string"
    /// The text of the version before, while the changes are shown
    property var before: null
    property bool editing: false

    ChatCall { id: line; store: root.store }
    title: root.file.name
    onFileChanged: root.load()
    Component.onCompleted: root.load()
    function load() {
        root.held = null; root.before = null; root.trouble = ""; root.versions = []; root.version = 0; root.editing = false
        const file = root.file, mine = () => root.file === file
        if (root.inProject) {
            line.ask("project_file", { id: file.project, name: file.name }, r => { if (mine()) root.held = r }, why => { if (mine()) root.trouble = why })
            return
        }
        line.ask("file_versions", { id: file.id }, list => {
            if (!mine()) return
            root.versions = list || []
            root.turn(file.version || root.versions.length || 1)
        }, () => { if (mine()) root.turn(file.version || 1) })
    }
    function turn(version) {
        root.version = version
        root.before = null
        const file = root.file
        line.ask("file_get", { id: file.id, version: version }, r => { if (root.file === file && root.version === version) root.held = r }, why => { if (root.file === file) root.trouble = why })
    }
    function compare() {
        if (root.before !== null) { root.before = null; return }
        line.ask("file_get", { id: root.file.id, version: root.version - 1 }, r => root.before = r.text || "", root.store.complain)
    }
    function keep(words) {
        const app = root.app, file = root.file
        app.store.link.ask("file_change", { id: file.id, text: words }, r => {
            if (app.session) app.session.renew(r)
            if (!root || root.file !== file) return
            root.editing = false
            app.show(Object.assign({}, file, r))
        }, app.store.complain)
    }
    /// The passage that is marked gets a remark, written in the field
    function remark() {
        const passage = page.item && page.item.text && page.item.text.picker.some ? page.item.text.passage() : null
        if (!passage) return -1
        page.item.text.picker.clear()
        return root.app.target.mark(root.inProject ? { name: root.file.name, quote: passage.quote, nth: passage.nth } : { file: root.file.id, name: root.file.name, quote: passage.quote, nth: passage.nth })
    }

    acts: [
        ChatAct { visible: root.versions.length > 1; width: 24; iconName: "chevron-left"; says: "The version before"; enabled: root.version > 1 && !root.editing; onClicked: root.turn(root.version - 1) },
        Label { visible: root.versions.length > 1; height: Theme.control; color: Theme.textMuted; text: root.version + " of " + root.versions.length },
        ChatAct { visible: root.versions.length > 1; width: 24; iconName: "chevron-right"; says: "The version after"; enabled: !root.newest; onClicked: root.turn(root.version + 1) },
        ChatAct { visible: root.text && !root.inProject; iconName: "pencil"; says: root.newest ? "Change it here" : "Only the newest version can be changed"; enabled: root.newest; checked: root.editing; onClicked: root.editing = !root.editing },
        ChatAct { visible: root.text; iconName: "copy"; says: "Copy all of it"; onClicked: { Quickshell.execDetached(["wl-copy", "--", root.held.text]); Sounds.play("copy") } },
        ChatAct { visible: !root.inProject && root.store.projects.length > 0; id: into; iconName: "folder"; says: "Keep it in a project"; open: places.visible; onClicked: places.popup(into, 0, into.height) },
        ChatAct { iconName: "download"; says: "Save it to the downloads"; onClicked: root.save() }
    ]
    function save() {
        if (root.inProject) { Quickshell.execDetached(["xdg-open", root.held.path]); return }
        const store = root.store
        store.link.ask("file_save", { id: root.file.id, version: root.version }, r => store.tell("The file is in the downloads.", r.path), store.complain)
    }
    ChatPop {
        id: places
        Instantiator {
            model: root.store.projects
            delegate: MenuItem { required property var modelData; iconName: "folder"; text: modelData.name; onTriggered: root.store.link.ask("file_keep", { id: root.file.id, project: modelData.id }, () => root.store.tell("The file is in the project " + modelData.name + "."), root.store.complain) }
            onObjectAdded: (index, object) => places.insertItem(index, object)
            onObjectRemoved: (index, object) => places.removeItem(object)
        }
    }

    ChatWait { anchors { fill: parent; rightMargin: root.inset } visible: root.held === null; trouble: root.trouble; text: "The file is being read"; onAgain: root.load() }
    Loader {
        id: page
        active: root.held !== null
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: foot.top }
        sourceComponent: root.editing ? desk : root.before !== null ? changes : root.picture ? picture : root.text ? reading : other
    }
    Component { id: reading; ChatPage { app: root.app; source: root.held.text; plain: !root.markdown; file: root.file } }
    Component { id: desk; ChatDesk { source: root.held.text; onKept: words => root.keep(words); onShut: root.editing = false } }
    Component { id: changes; ChatDiff { before: root.before; after: root.held.text } }
    Component { id: picture; Item { Image { anchors { fill: parent; rightMargin: root.inset; bottomMargin: Theme.space4 } source: "file://" + root.held.path; sourceSize.width: 2048; fillMode: Image.PreserveAspectFit; verticalAlignment: Image.AlignTop; asynchronous: true; mipmap: true } } }
    Component {
        id: other
        Item {
            Column {
                anchors { centerIn: parent; horizontalCenterOffset: -root.inset / 2 }
                spacing: Theme.space3
                Label { anchors.horizontalCenter: parent.horizontalCenter; color: Theme.textMuted; text: "This file opens in a program of its own." }
                Button { anchors.horizontalCenter: parent.horizontalCenter; text: "Open it"; onClicked: Quickshell.execDetached(["xdg-open", root.held.path]) }
            }
        }
    }
    Item {
        id: foot
        visible: root.about !== null && !root.editing
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; rightMargin: root.inset }
        height: visible ? 48 : 0
        Label { id: since; anchors { left: parent.left; top: note.top } color: Theme.textFaint; text: root.about ? Lists.moment(root.about.at) : "" }
        Label { id: note; anchors { left: since.right; leftMargin: since.text === "" ? 0 : Theme.space3; right: differ.visible ? differ.left : parent.right; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; color: Theme.textMuted; text: root.about ? root.about.note || (root.about.who === "me" ? "Changed by hand" : "Written by " + root.app.store.name(root.about.who)) : "" }
        Button { id: differ; visible: root.version > 1 && root.text; anchors { right: parent.right; verticalCenter: parent.verticalCenter } variant: "quiet"; text: root.before !== null ? "Show the file" : "Show changes"; onClicked: root.compare() }
    }
}
