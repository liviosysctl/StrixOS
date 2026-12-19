// A plate of the board on Desktop 0 (DeskZero): GLaDOS put it there through the backend
// (board_put), and it shows one fixed kind of data, fetched here through strix-assistant:
//   list    the open to-dos of a list (arg: its name); a tick closes one
//   days    the calendar of the next days (arg: how many)
//   item    one item (arg: its key), its text
//   search  the items that match words (arg: the words)
//   staff   the messages of the staff not acknowledged yet
//   text    a short text of GLaDOS (arg: the text)
// Nothing on it runs code of the model: the kinds are this file's, the data the backend's.
import QtQuick
import Strix
import Aperture

Plate {
    id: root

    property var plate
    property var backend
    property bool active: false
    property var rows: []

    name: "board-" + plate.id
    cellW: 3
    cellH: plate.kind === "text" || plate.kind === "item" ? 3 : 2
    title: plate.title
    status: ({ list: "To-dos", days: "Calendar", item: plate.arg, search: "Search", staff: "Staff", text: "GLaDOS" })[plate.kind] || ""

    function day(iso) { return Qt.formatDateTime(new Date(iso), "ddd HH:mm") }

    function load() {
        const k = root.plate.kind, arg = root.plate.arg
        if (k === "list") {
            root.backend.call("items", { kind: "todo", status: "open", list: arg, limit: 20 }, r =>
                root.rows = (r || []).map(t => ({ key: t.key, text: t.title, end: t.due ? Qt.formatDateTime(new Date(t.due), "d MMM") : "", check: true })))
        } else if (k === "days") {
            const from = new Date()
            from.setHours(0, 0, 0, 0)
            const to = new Date(from.getTime() + (parseInt(arg) || 7) * 24 * 3600 * 1000)
            root.backend.call("calendar", { from: from.toISOString(), to: to.toISOString() }, r =>
                root.rows = (r || []).map(i => ({ code: i.kind === "event" ? root.day(i.starts_at) : (i.due ? root.day(i.due) : ""), text: i.title })))
        } else if (k === "item") {
            root.backend.call("item", { key: arg }, r => root.rows = r ? [{ text: r.title, body: r.body || "" }] : [])
        } else if (k === "search") {
            root.backend.call("search", { q: arg }, r => root.rows = ((r && r.items) || []).map(i => ({ code: i.key, text: i.title })))
        } else if (k === "staff") {
            root.backend.call("messages", { limit: 30 }, r =>
                root.rows = (r || []).filter(m => !m.acked_at).map(m => ({ code: Qt.formatDateTime(new Date(m.created_at), "HH:mm"), text: m.text })))
        }
    }
    Component.onCompleted: load()
    onActiveChanged: if (active) load()
    Timer { interval: 60000; running: root.active && root.plate.kind !== "text"; repeat: true; onTriggered: root.load() }

    // A text of GLaDOS, or the text of an item
    Type {
        visible: root.plate.kind === "text" || root.plate.kind === "item"
        width: parent ? parent.width : 0
        style: "body"
        wrapMode: Text.WordWrap
        elide: Text.ElideRight
        maximumLineCount: 9
        text: root.plate.kind === "text" ? root.plate.arg : (root.rows.length > 0 ? root.rows[0].body || root.rows[0].text : "")
    }

    Repeater {
        model: root.plate.kind === "text" || root.plate.kind === "item" ? [] : root.rows.slice(0, root.cellH * 2)
        Entry {
            required property var modelData
            checkable: !!modelData.check
            code: modelData.code || ""
            text: modelData.text
            end: modelData.end || ""
            endCode: true
            onToggled: checked => {
                if (!checked || !modelData.key) return
                root.rows = root.rows.filter(r => r.key !== modelData.key)
                root.backend.call("item_update", { key: modelData.key, status: "done" }, () => {})
            }
        }
    }
    Entry {
        visible: root.plate.kind !== "text" && root.plate.kind !== "item" && root.rows.length === 0
        quiet: true
        text: "Nothing here."
    }
}
