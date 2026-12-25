// The left side: the search over every talk, the staff by their faces, the projects, the talks. A face
// begins a talk with that one, or opens the one in which it waits; the plus after them begins a talk
// with several. The arrows walk through all of it. A hair line parts it from the page, as in the Strix app.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

Item {
    id: root

    required property var app
    readonly property var store: root.app.store
    readonly property bool searching: find.text.trim() !== ""
    /// The talks out of the archive, once they were asked for
    property var old: null
    property var hits: null
    readonly property int inset: Theme.space3
    /// Room at both sides of the lists for the ring around what has the focus
    readonly property int ring: Theme.space1

    function search() { find.field.forceActiveFocus(); find.field.selectAll() }
    /// True when there was a search to leave
    function leave() { if (find.text === "" && !find.field.activeFocus) return false; find.text = ""; return true }
    function look() {
        const q = find.text.trim()
        if (q === "") { root.hits = null; return }
        root.store.link.ask("talks", { q: q }, r => { if (find.text.trim() === q) root.hits = r || [] }, why => { root.hits = []; root.store.complain(why) })
    }
    function away(talk) {
        root.store.leave(talk.id)
        undo.offer("Deleted " + undo.title(talk.title || "New chat"), () => root.store.keep(talk.id), () => root.store.drop(talk.id))
    }
    function archived() { root.store.link.ask("talks", { archived: true }, r => root.old = Lists.ordered(r || []), root.store.complain) }
    Connections { target: root.store; function onTalksChanged() { if (root.old) root.archived(); if (root.searching) pause.restart() } }

    width: 240 + 2 * root.inset
    Rectangle { anchors.right: parent.right; width: Theme.lineHair; height: parent.height; color: Theme.border }

    component Head: Label { x: Theme.space2; textStyle: "caption"; color: Theme.textFaint; height: 30; verticalAlignment: Text.AlignBottom; bottomPadding: Theme.space1 }

    Item {
        id: top
        x: root.inset
        y: root.inset
        width: parent.width - 2 * x
        height: Theme.control
        SearchField {
            id: find
            width: parent.width - fresh.width - Theme.space1
            placeholderText: "Search all chats"
            field.Accessible.name: "Search all chats"
            onTextChanged: if (text.trim() === "") root.hits = null; else pause.restart()
            onAccepted: if (found.count > 0) found.itemAtIndex(0).click()
            Keys.onDownPressed: if (root.searching) { if (found.count > 0) found.itemAtIndex(0).forceActiveFocus(Qt.TabFocusReason) } else list.headerItem.enter()
        }
        Timer { id: pause; interval: 180; onTriggered: root.look() }
        ChatAct { id: fresh; anchors.right: parent.right; iconName: "pencil"; says: "New chat"; keys: "Ctrl N"; onClicked: root.app.fresh() }
    }

    // ------------------------------------------------------------------ what was searched for
    ListView {
        id: found
        visible: root.searching
        anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: undo.top; margins: root.inset; leftMargin: root.inset - root.ring; rightMargin: root.inset - root.ring }
        leftMargin: root.ring
        contentX: -root.ring
        topMargin: root.ring
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        model: root.hits || []
        delegate: ChatRow {
            required property var modelData
            width: ListView.view.width - 2 * root.ring
            talk: modelData
            sought: find.text
            selected: root.app.isOpen(modelData.id)
            onClicked: root.app.open(modelData.id)
            onMenued: (x, y) => root.app.menuOf(modelData, this, x, y)
        }
        Label { visible: root.hits !== null && found.count === 0; width: parent.width - 2 * root.ring; topPadding: Theme.space3; leftPadding: Theme.space2; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "Nothing was said about that." }
    }

    // ------------------------------------------------------------------ everything else
    ListModel { id: rows }
    readonly property var shown: root.store.shownTalks
    onShownChanged: Lists.sync(rows, root.shown.map(t => t.id))
    Component.onCompleted: Lists.sync(rows, root.shown.map(t => t.id))

    ListView {
        id: list
        visible: !root.searching
        anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: undo.top; margins: root.inset; leftMargin: root.inset - root.ring; rightMargin: root.inset - root.ring }
        leftMargin: root.ring
        contentX: -root.ring
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        model: rows
        currentIndex: -1
        // The staff and the projects come after the chats, and Qt would let them grow out of sight at the
        // top: who has not scrolled stays at the top
        property real origin: 0
        property bool high: true
        onContentYChanged: if (originY === list.origin) list.high = contentY <= originY + 1
        onOriginYChanged: { list.origin = originY; if (list.high) Qt.callLater(list.positionViewAtBeginning) }
        /// Into sight, what the arrows have come to
        function bring(item) {
            const y = item.mapToItem(list, 0, 0).y, edge = Theme.space5, end = originY + contentHeight - height
            if (y < edge) contentY = Math.max(originY, contentY + y - edge)
            else if (y + item.height > height - edge) contentY = Math.max(originY, Math.min(end, contentY + y + item.height - height + edge))
        }
        delegate: ChatRow {
            required property string key
            width: ListView.view.width - 2 * root.ring
            talk: root.shown.find(t => t.id === key) || ({ id: key, who: [], title: "" })
            selected: root.app.isOpen(key)
            onClicked: root.app.open(key)
            onMenued: (x, y) => root.app.menuOf(talk, this, x, y)
        }
        header: Column {
            id: head
            width: ListView.view.width - 2 * root.ring
            topPadding: Theme.space1
            function enter() { faces.take(0) }
            ChatFaces {
                id: faces
                width: parent.width
                staff: root.store.staff
                chosen: root.app.view === "talk" && root.app.session ? root.app.session.who : []
                onChose: id => root.app.face(id)
                onPast: root.step(1, several)
                ChatSeveral { id: several; visible: root.store.staff.length > 0; on: root.app.choosing; onClicked: root.app.several() }
            }
            Item {
                width: parent.width
                height: 34
                Head { anchors.bottom: parent.bottom; text: "Projects" }
                ChatAct { anchors { right: parent.right; bottom: parent.bottom } width: 26; height: 26; iconName: "plus"; says: "New project"; onClicked: root.app.newProject() }
            }
            Repeater {
                model: root.store.projects.filter(p => !p.done)
                ListRow { required property var modelData; width: head.width; text: modelData.name; iconName: "folder"; selected: root.app.view === "project" && modelData.id === root.app.project; onClicked: root.app.openProject(modelData.id) }
            }
            Head { visible: rows.count > 0; text: "Chats" }
        }
        footer: Column {
            width: ListView.view.width - 2 * root.ring
            topPadding: Theme.space2
            ListRow { width: parent.width; iconName: root.old ? "chevron-down" : "chevron-right"; text: "Archive"; onClicked: if (root.old) root.old = null; else root.archived() }
            Repeater {
                model: root.old || []
                ChatRow { required property var modelData; width: parent.width; talk: modelData; selected: root.app.isOpen(modelData.id); onClicked: root.app.open(modelData.id); onMenued: (x, y) => root.app.menuOf(modelData, this, x, y) }
            }
            Label { visible: root.old !== null && root.old.length === 0; leftPadding: Theme.space2; height: Theme.control; color: Theme.textMuted; text: "Nothing is archived." }
        }
    }
    FadeEdge { flick: list }

    UndoLine { id: undo; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: root.inset; rightMargin: root.inset; bottomMargin: shown ? root.inset : 0 } active: root.app.shown }

    // ------------------------------------------------------------------ the keys
    /// To the row before or after the one with the focus, or after the one that is named
    function step(way, after) {
        const from = after || root.Window.activeFocusItem
        const next = from ? from.nextItemInFocusChain(way > 0) : null
        for (let p = next; p; p = p.parent) if (p === root) { next.forceActiveFocus(way > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason); if (list.visible) list.bring(next); return }
    }
    Keys.onUpPressed: root.step(-1)
    Keys.onDownPressed: root.step(1)
}
