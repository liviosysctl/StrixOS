// The window of the chat: the staff, the projects and the talks at the left, what is open beside them,
// and at the right what belongs to it: a file, a question on the side, what one of them remembers.
// Where there is no room for all three the one that was asked for last has it.
import QtQuick
import Strix

Stage {
    id: root

    required property var app
    readonly property var store: root.app.store
    readonly property alias side: left
    readonly property alias menu: talkmenu
    property bool keys: false
    /// The talk that is written in: the one at the side while there is one
    readonly property var pane: root.app.besideKind === "side" && right.item ? right.item.pane : centre.item && centre.item.remark ? centre.item : null
    readonly property bool gated: !root.store.fresh || root.store.place === "out"

    // What is in sight is read. The service takes a talk as read once it is asked for, so that is done for one
    // that was answered in while it stood here
    readonly property var unread: {
        if (!root.Window.active || root.app.view !== "talk") return null
        const seen = [root.app.session, root.app.besideKind === "side" ? root.app.beside.session : null].filter(s => s && s.loaded).map(s => s.talk)
        return root.store.talks.find(t => t.unread && seen.indexOf(t.id) >= 0) || null
    }
    onUnreadChanged: if (root.unread) root.store.sessions[root.unread.id].load()

    onGatedChanged: if (!root.gated) Qt.callLater(root.toField)
    Binding { target: root.app; property: "window"; value: root }
    Binding { target: root.app; property: "narrow"; value: root.width < 860 }
    Component.onDestruction: root.app.window = null

    function toField() { const p = root.app.besideKind === "side" ? root.pane : centre.item; if (p && p.toField) p.toField() }
    /// Opens or closes what stands beside, and the keys go along
    function turn(what) { root.app.toggle(what); Qt.callLater(() => { if (right.item && right.item.enter) right.item.enter(); else root.toField() }) }
    function search() { root.app.aired = root.app.narrow; left.search() }
    function rename() { if (centre.item && centre.item.rename) centre.item.rename() }
    /// A remark about what is marked, in a file or in the talk
    function remark() {
        if (root.app.besideKind === "file" && right.item && right.item.remark) {
            const key = right.item.remark()
            if (key >= 0) { const c = centre.item; if (c && c.writing !== undefined) c.writing = key; else root.toField(); return }
        }
        if (root.pane) root.pane.remark()
    }
    function along(way) {
        const all = root.store.shownTalks, at = all.findIndex(t => root.app.isOpen(t.id)), next = all[at < 0 ? 0 : (at + way + all.length) % all.length]
        if (next) root.app.open(next.id)
    }
    property string into: ""
    function choose(project) { root.into = project; files.active = true; files.item.open() }

    // Escape goes one step back, once nothing inside wanted it; a button that has the focus answers to
    // Return as it does to Space
    Keys.onEscapePressed: if (!(root.pane && root.pane.unpick()) && !left.leave()) root.app.back()
    Keys.onReturnPressed: event => { const i = root.Window.activeFocusItem; if (i && typeof i.click === "function") i.click(); else event.accepted = false }
    Keys.onEnterPressed: event => { const i = root.Window.activeFocusItem; if (i && typeof i.click === "function") i.click(); else event.accepted = false }
    // Letters typed while a button or a text has the focus are meant for the field
    Keys.onPressed: event => {
        const view = root.app.besideKind === "side" ? root.pane : centre.item
        if (event.matches(StandardKey.Paste) && view && view.paste) { view.paste(); event.accepted = true; return }
        if (event.text === "" || event.text <= " " || event.text === "\u007f" || event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier) || !view || !view.type) return
        view.type(event.text)
        event.accepted = true
    }
    ChatKeymap { id: keymap; app: root.app; window: root }

    ChatGate { anchors.fill: parent; visible: root.gated; app: root.app }

    Item {
        id: room
        visible: !root.gated
        readonly property real start: root.app.narrow ? 0 : left.width
        x: start
        width: root.width - start
        height: parent.height
        readonly property real share: root.app.beside === null ? 0 : width < 900 ? width : Math.round(root.app.besideKind === "file" || root.app.besideKind === "screen" ? width * 0.5 : Math.max(400, Math.min(460, width * 0.42)))

        Loader {
            id: centre
            focus: true
            visible: room.share < room.width
            width: room.width - room.share
            height: parent.height
            sourceComponent: root.gated || root.app.session === null && root.app.view === "talk" ? null : root.app.view === "project" ? project : root.app.view === "newproject" ? form : root.app.session.talk === "" && root.app.session.turns.count === 0 ? first : talk
        }
        Rectangle { visible: room.share > 0 && room.share < room.width; x: room.width - room.share; y: Theme.space4; width: Theme.lineHair; height: parent.height - 2 * y; color: Theme.border }
        FocusScope {
            x: room.width - room.share + Theme.lineHair
            width: room.share - Theme.lineHair
            height: parent.height
            visible: room.share > 0
            Loader { id: right; anchors.fill: parent; focus: true; sourceComponent: ({ file: file, files: files2, one: one, commands: commands, side: aside, screen: root.app.works(root.app.session) ? screen : null })[root.app.besideKind] || null }
        }
    }
    MouseArea { anchors.fill: parent; visible: root.app.narrow && root.app.aired; onClicked: root.app.back(); Rectangle { anchors.fill: parent; color: Theme.scrim } }
    ChatSide {
        id: left
        visible: !root.gated && (!root.app.narrow || root.app.aired)
        height: parent.height
        app: root.app
        // Over the page it needs a ground of its own
        Rectangle { visible: root.app.narrow; anchors.fill: parent; z: -1; color: Theme.surface }
    }
    // What is dropped on the window goes with the message, or into the project that is open
    DropArea {
        id: drop
        anchors.fill: room
        enabled: room.visible
        keys: ["text/uri-list"]
        onDropped: event => { root.into = root.app.view === "project" ? root.app.project : ""; root.app.add(event.urls, root.into); event.accept() }
        Rectangle {
            visible: drop.containsDrag
            anchors.fill: parent
            color: Theme.alpha(Theme.background, 0.86)
            border { width: Theme.lineBold; color: Theme.accent }
            Label { anchors.centerIn: parent; textStyle: "title"; text: root.app.view === "project" ? "Into the project" : "Add it to the message" }
        }
    }

    Component { id: talk; ChatTalk { app: root.app; session: root.app.session } }
    Component { id: first; ChatFirst { app: root.app; session: root.app.session } }
    Component { id: project; ChatProject { app: root.app; session: root.app.session } }
    Component { id: form; ChatProjectForm { app: root.app } }
    Component { id: file; ChatFile { app: root.app; file: root.app.beside } }
    Component { id: files2; ChatFiles { app: root.app; session: root.app.session } }
    Component { id: one; ChatOne { app: root.app; who: root.app.beside.who; part: root.app.beside.part } }
    Component { id: commands; ChatCommands { app: root.app } }
    Component { id: aside; ChatAside { app: root.app; session: root.app.beside.session } }
    Component { id: screen; ChatScreen { app: root.app; place: root.app.works(root.app.session) || ({ id: "", who: "", state: "gone" }) } }

    ChatMenu { id: talkmenu; app: root.app }
    Loader { id: files; active: false; source: "ChatChoose.qml"; onLoaded: item.chosen.connect(urls => root.app.add(urls, root.into)) }
    Loader { anchors.fill: parent; active: root.keys; focus: active; sourceComponent: Component { ChatKeys { groups: keymap.groups; onShut: { root.keys = false; root.app.toField() } Component.onCompleted: forceActiveFocus() } } }
}
