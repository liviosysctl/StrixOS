// The search over everything in the Strix app (Ctrl K): the parts, the things by their words, the
// machines, the pages by their names, and what stands in the docs, found by meaning (the index of
// the homelab). Up and Down choose, Return opens, Escape closes.
import QtQuick
import Strix
import "StrixAppMarkdown.js" as Markdown

Item {
    id: root

    required property var app
    readonly property var store: app.store
    property bool shown: false
    property var found: ({ items: [], docs: [] })
    property bool looking: false
    property int at: 0

    function show(text) {
        root.shown = true
        root.found = { items: [], docs: [] }
        field.text = text
        field.field.forceActiveFocus()
        if (root.store.docs.length === 0) root.store.loadDocs()
    }
    function hide() { root.shown = false; field.field.focus = false }
    // The window that opens again shows the part one asked for, not the search of the last time
    Connections { target: root.app; function onOpenChanged() { if (!root.app.open) root.hide() } }

    readonly property string words: field.text.trim()
    onWordsChanged: { root.at = 0; if (root.words.length > 1) later.restart(); else root.found = { items: [], docs: [] } }
    Timer {
        id: later
        interval: 180
        onTriggered: {
            const asked = root.words
            root.looking = true
            root.store.call("search", { q: asked }, r => { if (asked === root.words) { root.found = r || { items: [], docs: [] }; root.looking = false } })
        }
    }
    Connections { target: root.store; function onFailed(method) { if (method === "search") root.looking = false } }

    /// { group, icon, title, path, open }
    readonly property var hits: {
        const w = root.words.toLowerCase(), out = [], says = s => String(s).toLowerCase().indexOf(w) >= 0
        const add = (group, icon, title, path, open) => out.push({ group: group, icon: icon, title: title, path: path, open: open })
        const key = root.words.toUpperCase()
        if (/^[A-Z]{3,4}-\d+$/.test(key) && root.store.kindOf(key) !== "") add("Things", root.store.icon(root.store.kindOf(key)), key, ["Open it"], () => root.app.find(key))
        for (const p of root.app.parts) if (w === "" || says(p.title)) add("Parts", p.icon, p.title, [], () => root.app.go(p.id))
        if (w === "") {
            for (const r of root.app.recent) add("Read last", "book-open", Markdown.title(r.path), [r.repo.split("/")[1], r.path], () => root.app.read(r.repo, r.path))
            return out
        }
        for (const i of (root.found.items || []).slice(0, 8)) add("Things", root.store.icon(i.kind), i.title, [i.key].concat(i.status && i.status !== "open" ? [root.store.state(i.kind, i.status)] : []), () => root.app.find(i.key))
        for (const m of root.store.machines.filter(m => says((m.data || {}).name || m.title)).slice(0, 5)) add("Machines", "server", (m.data || {}).name || m.title, [root.store.health(m)], () => root.app.find(m.key))
        let pages = 0
        for (const d of root.store.docs) for (const p of d.pages || []) if (pages < 6 && (says(Markdown.title(p)) || says(p))) { pages++; add("Pages", "book-open", Markdown.title(p), [d.repo.split("/")[1], p], () => root.app.read(d.repo, p)) }
        const seen = {}
        for (const d of root.found.docs || []) {
            const id = d.repo + "/" + d.path + "#" + d.heading
            if (seen[id] || !/\.md$/i.test(d.path)) continue
            seen[id] = true
            const repo = d.repo.indexOf("/") > 0 ? d.repo : (root.store.docs.find(s => s.repo.split("/")[1] === d.repo) || { repo: "" }).repo
            // The search knows more repositories than the docs: what GLaDOS remembers is no page here
            const source = root.store.docs.find(s => s.repo === repo)
            if (!source || (source.pages || []).indexOf(d.path) < 0) continue
            add("In the docs", "scroll-text", Markdown.plain(d.heading || "") || Markdown.title(d.path), [repo.split("/")[1], Markdown.title(d.path)], () => root.app.read(repo, d.path, d.heading ? Markdown.anchor(String(d.heading).split(" › ").pop()) : ""))
        }
        return out
    }
    function open(hit) { if (!hit) return; root.hide(); hit.open() }
    function step(by) { if (root.hits.length > 0) { root.at = (root.at + by + root.hits.length) % root.hits.length; list.positionViewAtIndex(root.at, ListView.Contain) } }

    visible: opacity > 0
    enabled: shown
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }

    Rectangle { anchors.fill: parent; color: Theme.alpha(Theme.scrim, 0.5) }
    // look: pointer because it is the page behind the search, and Escape does the same
    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: root.hide(); onWheel: wheel => wheel.accepted = true }

    // Glass over glass would let the page through: the plate stands on the ground of the window
    Rectangle { anchors.fill: plate; radius: plate.radius; scale: plate.scale; color: Theme.background }
    // look: plate because it floats over the page while one looks for something
    Surface {
        id: plate
        width: Math.min(640, root.width - 2 * Theme.space5)
        height: Math.min(root.height - 2 * Theme.space7, field.height + 2 * inset + (root.hits.length > 0 || root.words !== "" ? list.contentHeight + Theme.space2 : 0) + (none.visible ? 60 : 0))
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Math.max(Theme.space6, root.height * 0.12) }
        elevation: "window"
        tint: Theme.surfaceRaised
        inset: Theme.space3
        scale: root.shown ? 1 : 0.98
        Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        MouseArea { anchors.fill: parent }

        SearchField {
            id: field
            x: plate.inset
            y: plate.inset
            width: plate.width - 2 * plate.inset
            placeholderText: "To-dos, notes, tickets, pages, machines"
            onAccepted: root.open(root.hits[root.at])
            Keys.onUpPressed: root.step(-1)
            Keys.onDownPressed: root.step(1)
            Keys.onTabPressed: root.step(1)
            Keys.onBacktabPressed: root.step(-1)
            Keys.onEscapePressed: root.hide()
        }
        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; margins: plate.inset; topMargin: Theme.space2 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.hits
            currentIndex: root.at
            delegate: Column {
                id: hit
                required property var modelData
                required property int index
                width: list.width
                Label {
                    visible: hit.index === 0 || root.hits[hit.index - 1].group !== hit.modelData.group
                    leftPadding: Theme.space2
                    topPadding: hit.index === 0 ? 0 : Theme.space2
                    bottomPadding: Theme.space1
                    textStyle: "micro"
                    color: Theme.textFaint
                    text: hit.modelData.group
                }
                SearchHit {
                    width: parent.width
                    iconName: hit.modelData.icon
                    text: hit.modelData.title
                    path: hit.modelData.path
                    selected: root.at === hit.index
                    onHoveredChanged: if (hovered) root.at = hit.index
                    onClicked: root.open(hit.modelData)
                }
            }
        }
        Label {
            id: none
            visible: root.words.length > 1 && root.hits.length === 0
            anchors { horizontalCenter: parent.horizontalCenter; top: field.bottom; topMargin: Theme.space5 }
            color: Theme.textMuted
            text: root.looking ? "Searching …" : root.store.trouble.search || "Nothing found."
        }
    }
}
