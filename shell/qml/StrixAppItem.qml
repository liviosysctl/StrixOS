// One thing of the Strix app, open beside the part one is in (StrixAppWindow): its key and kind,
// its title and text, both changed in place, its state, its facts, and what it points to and what
// points to it. A machine shows what the monitoring says and, where it is a container, what can be
// done to it.
import QtQuick
import Quickshell
import Strix
import "Due.js" as Due
import "StrixAppMarkdown.js" as Markdown

Item {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property string key: app.item
    property var item: null
    property bool missing: false
    readonly property string kind: item ? item.kind : store.kindOf(key)
    readonly property var facts: item ? item.data || {} : ({})
    readonly property var watch: kind === "asset" && item ? (store.machine(facts.name || item.title) || {}).monitoring || null : null
    /// The text is being written
    property bool writing: false

    // A hair line parts it from the part it belongs to
    Rectangle { width: Theme.lineHair; height: parent.height; color: Theme.border }

    function load() {
        const key = root.key
        if (key === "") return
        root.store.call("item", { key: key }, r => { if (key === root.key) { root.item = r; root.missing = !r } })
    }
    onKeyChanged: { save(); root.item = null; root.missing = false; root.writing = false; root.asked = ""; load() }
    Component.onCompleted: load()
    Connections {
        target: root.store
        function onChanged(key) { if (key === root.key) root.load() }
        function onFailed(method) { if (method === "item") root.missing = true; else if (method === "item_update") root.load() }
    }
    function set(patch) {
        root.item = Object.assign({}, root.item, patch)
        root.store.change(root.item.key, patch)
    }
    /// What was written goes to the backend; nothing where nothing changed
    function save() {
        if (!root.writing || !root.item) return
        root.writing = false
        if (body.text !== root.item.body) root.set({ body: body.text })
    }
    property string asked: ""

    // ------------------------------------------------------------------ The head
    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space5 }
        height: Theme.control
        Icon { id: sign; anchors.verticalCenter: parent.verticalCenter; name: root.store.icon(root.kind); color: Theme.textMuted }
        Label { id: code; anchors { left: sign.right; leftMargin: Theme.space2; verticalCenter: parent.verticalCenter } textStyle: "code"; text: root.key }
        Label { anchors { left: code.right; leftMargin: Theme.space2; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: Theme.textFaint; text: (root.store.kinds[root.kind] || { name: "" }).name }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            IconButton {
                id: bin
                visible: root.item !== null && root.kind !== "asset" && root.kind !== "incident"
                iconName: "trash-2"
                Accessible.name: "Delete"
                onClicked: root.asked = root.asked === "delete" ? "" : "delete"
                Hint { of: bin; text: "Delete" }
            }
            IconButton { id: shut; iconName: "x"; Accessible.name: "Close"; onClicked: root.app.item = ""; Hint { of: shut; text: "Close"; keys: "Esc" } }
        }
    }

    EmptyState {
        visible: root.missing
        anchors { left: parent.left; right: parent.right; top: head.bottom; margins: Theme.space5 }
        // It is gone only where the homelab says so; else it could just not be read
        readonly property string why: root.store.trouble.item || ""
        readonly property bool gone: why === "" || /^(no item|there is no)/i.test(why)
        title: gone ? "There is no " + root.key + "." : root.key + " cannot be read now."
        text: gone ? "It may have been deleted." : why
        action: gone ? "" : "Try again"
        onTriggered: { root.missing = false; root.load() }
    }

    Flickable {
        id: scroll
        visible: root.item !== null
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: Theme.space5; rightMargin: Theme.space5; topMargin: Theme.space4 }
        contentHeight: column.implicitHeight + Theme.space5
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            width: scroll.width
            spacing: Theme.space4

            // Only what cannot be brought back asks first
            Notice {
                visible: root.asked === "delete"
                width: parent.width
                kind: "error"
                word: "Delete it?"
                text: "This cannot be undone. Its links go too."
                action: "Delete"
                onTriggered: { const key = root.key; root.app.item = ""; root.store.remove(key) }
            }

            TextEdit {
                id: title
                width: parent.width
                readOnly: root.kind === "asset" || root.kind === "incident"
                wrapMode: TextEdit.Wrap
                // Names with figures in them are set in mono, as everywhere
                readonly property bool named: root.kind === "asset"
                font { family: named ? Theme.mono : Theme.serif; pixelSize: named ? Theme.space5 - 6 : Theme.styles.title.pixelSize; weight: Font.Medium }
                color: Theme.text
                selectionColor: Theme.accentSoft
                selectedTextColor: Theme.text
                text: root.item ? root.item.title : ""
                Keys.onReturnPressed: focus = false
                Keys.onEscapePressed: { text = root.item.title; focus = false }
                onActiveFocusChanged: if (!activeFocus && root.item && text.trim() !== "" && text.trim() !== root.item.title) root.set({ title: text.trim() })
            }

            Segmented {
                id: status
                visible: (root.store.states[root.kind] || []).length > 0 && root.kind !== "incident"
                readonly property var all: root.store.states[root.kind] || []
                model: all.map(s => s[1])
                currentIndex: Math.max(0, status.all.findIndex(s => root.item && s[0] === root.item.status))
                onActivated: index => root.set({ status: all[index][0] })
            }

            Properties {
                visible: model.length > 0
                width: parent.width
                model: {
                    const i = root.item, f = root.facts, w = root.watch, out = []
                    if (!i) return out
                    const add = (label, value, mono) => { if (value !== undefined && value !== null && value !== "") out.push({ label: label, value: String(value), mono: !!mono }) }
                    if (root.kind === "event") {
                        add("When", i.all_day ? root.store.when(i.starts_at) + ", all day" : root.store.when(i.starts_at, true) + (i.ends_at ? " to " + Qt.formatTime(new Date(i.ends_at), "hh:mm") : ""))
                    }
                    if (i.due) add("Due", root.store.when(i.due, true))
                    if (i.remind_at) add("Reminder", root.store.when(i.remind_at, true))
                    add("List", i.list)
                    add("Tags", (i.tags || []).join(", "))
                    if (root.kind === "asset") {
                        add("Address", f.address, true); add("Network", f.vlan)
                        add("Runs as", { "bare-metal": "A host of its own", "incus-container": "Container", "incus-vm": "Virtual machine", device: "Device" }[f.target] || f.target)
                        add("State", root.store.health(Object.assign({}, i, { monitoring: w })))
                        if (w && w.uptime) add("Up for", root.span(w.uptime))
                    }
                    if (root.kind === "incident") {
                        add("State", root.store.state("incident", i.status))
                        add("Symptom", f.symptom); add("From", f.source); add("Seen", (f.occurrences || 1) + (f.occurrences > 1 ? " times" : " time"))
                        if (f.first_seen) add("First", root.store.when(f.first_seen, true))
                        if (f.last_seen) add("Last", root.store.when(f.last_seen, true))
                        add("Cause", f.cause); add("Solution", f.solution); add("Fixed by", f.fixed_by)
                        if (f.failed && f.failed.length > 0) add("Did not help", f.failed.join("; "))
                        if (f.known_solution) add("Known from", f.known_solution.key + (f.known_solution.solution ? ": " + f.known_solution.solution : ""))
                    }
                    if (f.assignee) add("With", f.assignee)
                    // What the homelab filed by itself carries the name of its old service account
                    if (root.kind !== "asset" && root.kind !== "incident") add("From", /^glados/.test(i.created_by || "") ? "Homelab" : String(i.created_by || "").replace(/^[a-z]/, c => c.toUpperCase()))
                    add("Changed", root.store.ago(i.updated_at))
                    return out
                }
            }

            // The date of a to-do in a word: "fri", "24.12.", "tomorrow"; empty takes it away
            TextField {
                visible: root.kind === "todo" && root.item !== null && root.item.status === "open"
                width: parent.width
                placeholderText: root.item && root.item.due ? "Another day: fri, 24.12., tomorrow" : "Due on: fri, 24.12., tomorrow"
                onAccepted: {
                    const d = root.store.parseDay(text.trim())
                    if (!d) { error = "This is no day. Write fri, 24.12. or tomorrow."; shake(); return }
                    error = ""
                    text = ""
                    root.set({ due: Due.endOf(d).toISOString() })
                }
            }

            Column {
                visible: root.watch !== null
                width: parent.width
                spacing: Theme.space2
                Repeater {
                    model: root.watch ? [["Processor", root.watch.cpu], ["Memory", root.watch.memory], ["Disk", root.watch.disk]].filter(m => m[1] !== null && m[1] !== undefined) : []
                    Item {
                        id: gauge
                        required property var modelData
                        width: parent.width
                        height: 30
                        Label { text: gauge.modelData[0]; color: Theme.textMuted }
                        Label { anchors.right: parent.right; textStyle: "code"; color: gauge.modelData[1] >= 90 ? Theme.warning : Theme.text; text: Math.round(gauge.modelData[1]) + " %" }
                        ProgressBar { anchors.bottom: parent.bottom; width: parent.width; from: 0; to: 100; value: gauge.modelData[1] }
                    }
                }
            }
            StrixAppContainer { width: parent.width; name: root.kind === "asset" ? String(root.facts.name || (root.item ? root.item.title : "")) : ""; container: String(root.facts.target || "").startsWith("incus-") && !!root.item && root.item.status !== "planned" }

            // ------------------------------------------------------------------ The text
            Item {
                visible: root.kind !== "asset"
                width: parent.width
                height: root.writing ? pen.height + hands.height + Theme.space2 : Math.max(Theme.control, said.implicitHeight)
                StrixAppText {
                    id: said
                    visible: !root.writing
                    width: parent.width
                    source: root.item ? root.item.body : ""
                    onFollowed: link => root.app.follow(link)
                }
                Label { visible: !root.writing && root.item !== null && root.item.body === ""; color: Theme.textFaint; text: "There is no text yet."; anchors.verticalCenter: parent.verticalCenter }
                // look: plate because it is the field the text is written into
                Rectangle {
                    id: pen
                    visible: root.writing
                    width: parent.width
                    height: Math.max(160, body.implicitHeight + 2 * Theme.space3)
                    radius: Theme.radiusMd
                    color: Theme.surfaceSunken
                    border.width: Theme.lineHair
                    border.color: body.activeFocus ? Theme.focus : Theme.border
                    TextEdit {
                        id: body
                        anchors { fill: parent; margins: Theme.space3 }
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        color: Theme.text
                        selectionColor: Theme.accentSoft
                        selectedTextColor: Theme.text
                        font { family: Theme.mono; pixelSize: Theme.styles.body.pixelSize }
                        Keys.onPressed: event => { if (event.key === Qt.Key_S && event.modifiers & Qt.ControlModifier || event.key === Qt.Key_Return && event.modifiers & Qt.ControlModifier) { root.save(); event.accepted = true } }
                        Keys.onEscapePressed: root.writing = false
                    }
                }
                Row {
                    id: hands
                    visible: root.writing
                    anchors { right: parent.right; top: pen.bottom; topMargin: Theme.space2 }
                    spacing: Theme.space2
                    Button { variant: "quiet"; text: "Cancel"; onClicked: root.writing = false }
                    Button { variant: "primary"; text: "Save"; onClicked: root.save() }
                }
            }
            Row {
                visible: root.item !== null && !root.writing && root.kind !== "asset"
                spacing: Theme.space2
                Button { iconName: "pencil"; text: root.item && root.item.body !== "" ? "Edit" : "Write"; onClicked: { body.text = root.item.body; root.writing = true; body.forceActiveFocus() } }
                Button { visible: root.kind === "todo" && !!root.item && root.item.status === "open"; iconName: "ticket"; text: "Make it a ticket"; onClicked: root.ticket() }
            }
            Column {
                visible: root.kind === "incident" && !!root.item && root.item.status === "open"
                width: parent.width
                spacing: Theme.space2
                TextField { id: cause; width: parent.width; placeholderText: "Why it happened" }
                TextField { id: solution; width: parent.width; placeholderText: "What fixed it"; onAccepted: solve.clicked() }
                Button {
                    id: solve
                    text: "Resolve"
                    enabled: solution.text.trim() !== ""
                    onClicked: root.store.call("incident_resolve", { key: root.key, cause: cause.text.trim() || null, solution: solution.text.trim(), fixed_by: "Livio" }, () => { root.load(); root.store.loadIncidents() })
                }
            }

            // ------------------------------------------------------------------ What it is tied to
            Column {
                visible: root.item !== null
                width: parent.width
                spacing: Theme.space1
                readonly property var ties: root.item ? (root.item.links || []).map(l => Object.assign({ way: "" }, l)).concat((root.item.backlinks || []).map(l => Object.assign({ way: "points here" }, l))) : []
                Label { textStyle: "caption"; font.weight: Font.DemiBold; color: Theme.textMuted; text: "Tied to" }
                Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                References {
                    width: parent.width
                    model: parent.ties.map(l => ({ iconName: root.store.icon(l.kind), text: l.title, note: [l.key, l.way].filter(s => s).join(", "), key: l.key }))
                    onActivated: ref => root.app.show(ref.key)
                }
                TextField {
                    width: parent.width
                    placeholderText: "Tie to a key: TODO-12, NOTE-3"
                    onAccepted: {
                        const other = text.trim().toUpperCase()
                        if (!/^[A-Z]+-\d+$/.test(other)) { error = "This is no key. A key looks like TODO-12."; shake(); return }
                        error = ""
                        text = ""
                        root.store.call("link", { src: root.key, dst: other }, () => root.load())
                    }
                }
            }
        }
    }

    /// The to-do becomes a ticket: work with more than two states. The to-do is done with it
    function ticket() {
        const from = root.item
        root.store.create({ kind: "ticket", title: from.title, body: (from.body ? from.body + "\n\n" : "") + "From " + from.key + ".", tags: from.tags || [] }, made => {
            root.store.change(from.key, { status: "done" })
            if (made && made.key) root.app.find(made.key)
        })
    }
    function span(seconds) {
        const many = (n, w) => n + " " + w + (n === 1 ? "" : "s")
        return seconds < 5400 ? many(Math.round(seconds / 60), "minute") : seconds < 129600 ? many(Math.round(seconds / 3600), "hour") : many(Math.round(seconds / 86400), "day")
    }
}
