// The docs in the Strix app: the Markdown of the knowledge repositories as it stands on Forgejo.
// At the left the pages as a tree, in the middle the page, at the right its outline. A link goes to
// the page beside it, a key (TODO-12) opens its thing. The field finds pages by their names; what
// stands in them is found with Ctrl K.
import QtQuick
import Quickshell
import Strix
import "StrixAppMarkdown.js" as Markdown

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: sheet
    readonly property var store: app ? app.store : null
    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: if (live && store.docs.length === 0) store.loadDocs()

    readonly property var doc: app ? app.doc : null
    readonly property string id: doc ? doc.repo + "/" + doc.path : ""
    /// The page as it was read: { repo, branch, path, text, author, updated_at, change }
    property var page: null
    property bool reading: false
    onIdChanged: load()
    Component.onCompleted: load()
    onDocChanged: if (page && doc && page.repo === doc.repo && page.path === doc.path) jump()
    function load() {
        if (root.id === "" || !root.store) return
        const asked = root.id
        root.reading = true
        root.store.call("doc", { repo: root.doc.repo, path: root.doc.path }, r => {
            if (asked !== root.id) return
            root.page = r
            root.reading = false
            root.reveal()
            Qt.callLater(root.jump)
        })
    }
    onStoreChanged: load()
    Connections { target: root.store; function onFailed(method) { if (method === "doc") { root.reading = false; root.page = null } } }

    readonly property var blocks: page ? Markdown.blocks(page.text) : []
    readonly property var outline: root.blocks.map((b, i) => ({ block: b, index: i })).filter(e => e.block.type === "heading" && e.block.level > 1 && e.block.level < 4)
    function jump() {
        const a = root.doc ? root.doc.anchor : ""
        const i = a === "" ? -1 : root.blocks.findIndex(b => b.type === "heading" && b.anchor === a)
        if (i >= 0) sheet.positionViewAtIndex(i, ListView.Beginning); else sheet.positionViewAtBeginning()
    }

    // ------------------------------------------------------------------ The tree
    property var opened: ({})
    function toggle(id) { root.opened = Object.assign({}, root.opened, { [id]: !root.opened[id] }) }
    /// The folders over the page that is open stand open
    function reveal() {
        const o = Object.assign({}, root.opened), parts = root.doc.path.split("/").slice(0, -1)
        o[root.doc.repo] = true
        let at = root.doc.repo + ":"
        for (const p of parts) { at += p + "/"; o[at] = true }
        root.opened = o
    }
    readonly property string words: finder.text.trim().toLowerCase()
    readonly property var rows: {
        if (!store) return []
        const out = []
        for (const source of store.docs) {
            const pages = Markdown.tree(source.pages || [])
            if (root.words !== "") {
                for (const p of pages) if (p.path !== "" && (p.name + " " + p.path).toLowerCase().indexOf(root.words) >= 0) out.push({ name: p.name, repo: source.repo, path: p.path, depth: 0, note: p.path.split("/").slice(0, -1).join(" / "), folder: "" })
                continue
            }
            const open = root.opened[source.repo] !== undefined ? root.opened[source.repo] : true
            out.push({ name: source.repo.split("/")[1], repo: source.repo, path: "", depth: 0, folder: source.repo, open: open, top: true, note: source.error ? "cannot be read" : "" })
            if (!open) continue
            for (const p of pages) {
                // In a folder that is shut, or in one inside it
                let hidden = false, at = source.repo + ":"
                for (const part of p.inside.split("/").filter(s => s)) { at += part + "/"; if (!root.opened[at]) { hidden = true; break } }
                if (hidden) continue
                const id = p.folder !== "" ? source.repo + ":" + p.folder : ""
                out.push({ name: p.name, repo: source.repo, path: p.path, depth: p.depth + 1, folder: id, open: id !== "" && !!root.opened[id], note: "" })
            }
        }
        return out
    }

    readonly property bool roomy: width > 1040
    Item {
        id: tree
        width: Math.max(210, Math.min(270, root.width * 0.24))
        height: parent.height
        // A hair line parts it from the page, over the whole height of the window
        Rectangle { x: parent.width + Theme.space5; y: -Theme.space5; width: Theme.lineHair; height: parent.height + Theme.space5 + Theme.space3; color: Theme.border }
        SearchField { id: finder; width: parent.width; placeholderText: "Find a page"; onAccepted: { const hit = root.rows.find(r => r.path !== ""); if (hit) { root.app.read(hit.repo, hit.path, ""); text = "" } } }
        ListView {
            // The arrows go from row to row by the window (StrixAppWindow)
            keyNavigationEnabled: false
            anchors { left: parent.left; right: parent.right; top: finder.bottom; bottom: parent.bottom; topMargin: Theme.space3 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: ScriptModel { values: root.rows; objectProp: "path" }
            // The rows change as folders open: by index, the list keeps its place
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool here: root.doc !== null && modelData.path !== "" && root.doc.repo === modelData.repo && root.doc.path === modelData.path
                width: ListView.view.width
                height: modelData.top ? Theme.control + Theme.space1 : 27
                Rectangle { anchors.fill: parent; radius: Theme.radiusSm; color: row.here ? Theme.surfaceRaised : over.hovered ? Theme.alpha(Theme.surfaceRaised, 0.6) : "transparent" }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { row.pick(); sheet.forceActiveFocus() } }
                StrixAppFocus { name: row.modelData.name; radius: Theme.radiusSm; onPressed: row.pick() }
                function pick() { if (row.modelData.path !== "") root.app.read(row.modelData.repo, row.modelData.path, ""); if (row.modelData.folder !== "" && !(row.modelData.path !== "" && row.modelData.open && !row.here)) root.toggle(row.modelData.folder) }
                Icon {
                    id: fold
                    visible: row.modelData.folder !== ""
                    x: Theme.space1 + row.modelData.depth * 12
                    anchors.verticalCenter: parent.verticalCenter
                    size: 14
                    name: row.modelData.open ? "chevron-down" : "chevron-right"
                    color: Theme.textFaint
                }
                Label {
                    anchors { left: fold.right; leftMargin: Theme.space1; right: note.left; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    textStyle: row.modelData.top ? "label" : "body"
                    color: row.here || row.modelData.top ? Theme.text : Theme.textMuted
                    text: row.modelData.name
                }
                Label { id: note; anchors { right: parent.right; rightMargin: Theme.space1; verticalCenter: parent.verticalCenter } width: Math.min(implicitWidth, row.width * 0.45); elide: Text.ElideLeft; textStyle: "micro"; color: Theme.textFaint; text: row.modelData.note }
            }
        }
        Label { visible: root.store && root.store.docs.length === 0; anchors.centerIn: parent; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; textStyle: "caption"; color: Theme.textMuted; text: root.store ? root.store.trouble.docs || "Reading the list of pages …" : "" }
    }

    // ------------------------------------------------------------------ The page
    Item {
        id: paper
        anchors { left: tree.right; leftMargin: Theme.space5; right: parent.right; top: parent.top; bottom: parent.bottom }
        clip: true

        EmptyState {
            visible: root.doc === null
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.space5, 440)
            title: "No page is open."
            text: "Pick one at the left, or press Ctrl K and search in your own words."
        }
        EmptyState {
            visible: root.doc !== null && root.page === null && !root.reading
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.space5, 440)
            title: "This page cannot be read."
            text: root.store ? root.store.trouble.doc || "" : ""
            action: "Try again"
            onTriggered: root.load()
        }

        // Where it stands, who changed it last, and the way to it on Forgejo
        Item {
            id: bar
            visible: root.page !== null
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.space5 }
            height: Theme.control
            // It also tells that the arrows move the page
            Rectangle { anchors { bottom: parent.bottom; bottomMargin: -Theme.space1 } width: parent.width; height: Theme.lineHair; color: sheet.activeFocus ? Theme.focus : Theme.border }
            Label {
                anchors { left: parent.left; right: last.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
                elide: Text.ElideMiddle
                textStyle: "caption"
                color: Theme.textFaint
                text: root.page ? [root.page.repo.split("/")[1]].concat(root.page.path.replace(/\.md$/, "").split("/")).join("  ›  ") : ""
            }
            Label {
                id: last
                anchors { right: out.left; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
                textStyle: "caption"
                color: Theme.textMuted
                text: root.page && root.page.updated_at ? (root.page.author ? root.page.author + ", " : "") + root.store.ago(root.page.updated_at) : ""
            }
            Button { id: out; anchors { right: parent.right; verticalCenter: parent.verticalCenter } variant: "quiet"; iconName: "arrow-up-right"; text: "Forgejo"; onClicked: Quickshell.execDetached(["xdg-open", "https://git.strix-lab.ch/" + root.page.repo + "/src/branch/" + root.page.branch + "/" + encodeURI(root.page.path)]) }
        }
        ListView {
            id: sheet
            /// Lines stay short enough to read, about 80 letters; code has more room, a table takes
            /// what is there. All of it begins at the same edge
            readonly property real measure: 560
            // The arrows move the page while it has the focus
            activeFocusOnTab: true
            keyNavigationEnabled: false
            function move(by) { contentY = Math.max(originY, Math.min(Math.max(originY, originY + contentHeight - height), contentY + by)) }
            Keys.onDownPressed: move(64)
            Keys.onUpPressed: move(-64)
            Keys.onSpacePressed: move(height * 0.9)
            readonly property bool guided: root.roomy && root.outline.length > 2
            readonly property real room: paper.width - Theme.space5 - (guided ? guide.width + Theme.space5 : 0)
            visible: root.page !== null
            opacity: root.reading ? 0.5 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
            anchors { left: parent.left; leftMargin: Theme.space5; top: bar.bottom; bottom: parent.bottom; topMargin: Theme.space5 }
            width: room
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 1600
            model: root.blocks
            footer: Item { width: 1; height: Theme.space7 }
            delegate: StrixAppBlock {
                required property var modelData
                required property int index
                width: Math.min(sheet.room, ({ table: 1080, code: 860, image: 860 })[modelData.type] || sheet.measure)
                size: 15
                height: implicitHeight
                block: modelData
                first: index === 0
                repo: root.page ? root.page.repo : ""
                path: root.page ? root.page.path : ""
                onFollowed: link => root.app.follow(link)
            }
            /// The heading one reads under
            readonly property int at: { contentY; const i = indexAt(10, contentY + 80); return i < 0 ? 0 : i }
        }
        ListView {
            // The arrows go from row to row by the window (StrixAppWindow)
            keyNavigationEnabled: false
            id: guide
            visible: sheet.guided && root.page !== null
            anchors { right: parent.right; top: bar.bottom; bottom: parent.bottom; topMargin: Theme.space5; bottomMargin: Theme.space5 }
            width: 210
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.outline
            readonly property int current: { let n = -1; for (let i = 0; i < root.outline.length; i++) if (root.outline[i].index <= sheet.at) n = i; return n }
            onCurrentChanged: if (current >= 0) positionViewAtIndex(current, ListView.Contain)
            delegate: Item {
                id: mark
                required property var modelData
                required property int index
                width: guide.width
                height: words.implicitHeight + 8
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: sheet.positionViewAtIndex(mark.modelData.index, ListView.Beginning) }
                StrixAppFocus { name: words.text; radius: Theme.radiusSm; onPressed: sheet.positionViewAtIndex(mark.modelData.index, ListView.Beginning) }
                Rectangle { width: Theme.lineBold; height: parent.height; color: guide.current === mark.index ? Theme.accent : Theme.border; Behavior on color { ColorAnimation { duration: Theme.durFast } } }
                Label {
                    id: words
                    anchors { left: parent.left; right: parent.right; leftMargin: Theme.space3 + (mark.modelData.block.level - 2) * 10; verticalCenter: parent.verticalCenter }
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textStyle: "caption"
                    color: guide.current === mark.index || over.hovered ? Theme.text : Theme.textMuted
                    text: Markdown.plain(mark.modelData.block.text)
                }
            }
        }
    }
}
