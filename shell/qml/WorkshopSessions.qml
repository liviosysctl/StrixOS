// The sessions of Claude Code: those at work and those that wait first, then the old ones. Enlarged the open one says
// where it stands, and goes on with one press.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root
    property WorkshopTile tile
    readonly property var groups: [{ title: "At work", state: "runs" }, { title: "Wait for you", state: "waits" }, { title: "Open", state: "open" }, { title: "Earlier", state: "old" }, { title: "Not known whether they run", state: "unknown" }]
    readonly property var of: WorkshopStore.talked
    readonly property real more: Math.max(0, 2 * tile.grown - 1)
    /// Its card, where one waits
    readonly property var card: WorkshopStore.open.find(c => c.ask.session !== "" && c.ask.session === of?.id) ?? null
    function called(s) { return s.title || s.asked || "" }
    /// A session that has put a card down waits, whatever it does meanwhile
    function state(s) { return s.state !== "old" && s.state !== "unknown" && WorkshopStore.open.some(c => c.ask.session === s.id) ? "waits" : s.state }
    function found(s) { const f = tile.open ? search.text.toLowerCase().trim() : ""; return f === "" || [s.title, s.asked, s.last, s.folder, s.branch].join(" ").toLowerCase().includes(f) }

    /// The window it runs in: that of a program it was started from
    readonly property var window: Hyprland.toplevels.values.find(t => (of?.from ?? []).includes(t.lastIpcObject?.pid)) ?? null
    /// Why it was not opened, and which one that was
    property var error: null
    property bool sent: false
    function go() {
        if (window) { window.wayland?.activate(); return }
        const id = of.id
        sent = true
        error = null
        WorkshopStore.request({ do: "go", session: id }, () => sent = false, text => { sent = false; error = { id: id, text: text } })
    }

    WorkshopHead { id: head; text: "Sessions" }
    SearchField { id: search; x: Theme.space4; y: 66; width: list.width; visible: opacity > 0; opacity: root.more; enabled: root.tile.open; placeholderText: "Search" }

    Flickable {
        id: list
        x: Theme.space4 - 4
        y: root.tile.mix(58, 114)
        width: root.tile.mix(root.tile.place.width - 2 * x, 400)
        height: parent.height - y - Theme.space3
        contentHeight: rows.height
        interactive: root.tile.open
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: rows
            width: list.width
            Repeater {
                model: root.groups
                Column {
                    id: group
                    required property var modelData
                    readonly property var held: WorkshopStore.sessions.filter(s => root.state(s) === modelData.state && root.found(s))
                    width: rows.width
                    visible: held.length > 0
                    Label { x: Theme.space3; height: 30; opacity: root.tile.open || group.y + 90 <= list.height ? 1 : 0; text: group.modelData.title; textStyle: "caption"; color: Theme.textFaint }
                    Repeater {
                        model: group.held
                        Item {
                            id: entry
                            // On the dashboard no row is shown by half
                            opacity: root.tile.open || group.y + y + height <= list.height ? 1 : 0
                            required property var modelData
                            width: rows.width
                            height: 60
                            Glide { visible: row.chosen; width: parent.width; height: parent.height; opacity: root.tile.grown }
                            WorkshopRow { id: row; anchors.fill: parent; title: root.called(entry.modelData); note: (entry.modelData.folder ? Words.last(entry.modelData.folder) + ", " : "") + Words.when(entry.modelData.at, WorkshopStore.now); chosen: root.tile.open && root.of?.id === entry.modelData.id; onClicked: WorkshopStore.talk(entry.modelData.id) }
                        }
                    }
                    Item { width: 1; height: Theme.space2 }
                }
            }
        }
    }

    EmptyState { visible: root.more > 0 && !root.of; opacity: root.more; anchors.centerIn: parent; title: "No sessions"; text: "What you do with Claude Code on this machine stands here." }
    Rectangle { x: 400 + 2 * Theme.space4; y: 66; width: Theme.lineHair; height: parent.height - y - Theme.space4; color: Theme.rowLine; opacity: root.of ? root.more : 0 }
    Flickable {
        x: 400 + 2 * Theme.space4 + Theme.space6
        y: 62
        width: Math.min(860, root.tile.full.width - x - Theme.space6)
        height: root.height - y - Theme.space3
        visible: opacity > 0
        opacity: root.of ? root.more : 0
        contentHeight: body.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: body
            width: parent.width
            spacing: Theme.space4
            Label { width: parent.width; text: root.of ? root.called(root.of) : ""; textStyle: "title"; elide: Text.ElideRight; maximumLineCount: 1 }
            Row {
                spacing: Theme.space2
                Button { visible: root.of?.state === "old" || !!root.window; text: root.of?.state === "old" ? "Go on with it" : "Go to its window"; variant: "primary"; iconName: root.of?.state === "old" ? "play" : "app-window"; enabled: !root.sent; onClicked: root.go() }
                Button { visible: !!root.card; text: "See what it asks"; onClicked: WorkshopStore.ask(root.card.id) }
            }
            Notice { width: parent.width; visible: !!root.error && root.error.id === root.of?.id; kind: "error"; word: "Not opened"; text: root.error?.text ?? "" }
            component Said: Column {
                id: said
                property string head
                property string text
                width: body.width
                visible: text !== ""
                spacing: Theme.space1
                Label { text: said.head; textStyle: "caption"; color: Theme.textFaint }
                Label { width: Math.min(parent.width, 700); text: said.text; textFormat: Text.PlainText; wrapMode: Text.WordWrap; maximumLineCount: 16; elide: Text.ElideRight }
            }
            Said { head: "You asked last"; text: root.of?.asked ?? "" }
            Said { head: "Where it stands"; text: root.of?.last ?? "" }
            Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.rowLine }
            Properties { width: parent.width; model: !root.of ? [] : [{ label: "Last used", value: Words.when(root.of.at, WorkshopStore.now) }, { label: "Folder", value: Words.short(root.of.folder ?? "", Quickshell.env("HOME")) }, { label: "Branch", value: root.of.branch ?? "" }].filter(p => p.value !== "") }
        }
    }
}
