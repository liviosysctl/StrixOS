// One folder: its name, the way to it, and what lies in it, as a list or as tiles. Letters typed narrow it at once, the
// arrows walk, Return opens, Space looks at a file, Backspace goes up. It has tabs of its own; two panes stand side by
// side when the window is split.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Strix
import "FilesWords.js" as Words

FocusScope {
    id: root

    required property var store
    required property string name
    property Item glass: null
    property real air: Theme.space5
    /// It is the one the keys act on; the only one is always that
    property bool active: true
    property bool alone: true
    property string start
    /// What another program waits for (FilesAnswer): only what fits it is shown
    property var request: null
    /// The folder it began in may not exist: then it is the home
    property bool lenient: false
    /// Folders are asked for: the one in sight, until another is chosen in it
    readonly property bool folders: ["folder", "saves"].includes(request?.request.kind)
    /// Paths that are chosen as the window opens
    property var shown: []
    /// The first of them is looked at, too
    property bool looks: false
    signal said(string text, var undo)
    signal looked(var of)
    function peek(e) { looked(Object.assign({}, e, { size: heavy(e) })) }
    signal asked(string what, var chosen)
    signal pinned(string path)
    signal used()
    signal emptied(var all)

    // Where one is

    /// { path, back, forward, view }
    property var tabs: [{ path: start, back: [], forward: [], view: "list" }]
    property int tab: 0
    readonly property var here: tabs[tab]
    readonly property string path: here.path
    readonly property bool bin: path === "trash:"
    readonly property string view: here.view
    function set(what) { const all = tabs.slice(); all[tab] = Object.assign({}, all[tab], what); tabs = all }
    /// The row the keys stood on in a folder, to find it again
    property var stood: ({})

    function go(to, from) {
        if (to === path && hits === null) return
        hits = null
        if (to === path) return load("")
        stood[path] = chosen[0] ?? ""
        if (!from) set({ path: to, back: here.back.concat(path), forward: [] })
        else if (from === "back") set({ path: to, back: here.back.slice(0, -1), forward: [path].concat(here.forward) })
        else set({ path: to, back: here.back.concat(path), forward: here.forward.slice(1) })
        load(stood[to] ?? "")
    }
    function back() { if (hits !== null) { hits = null; load(""); ended() } else if (here.back.length > 0) go(here.back[here.back.length - 1], "back") }
    function onward() { if (here.forward.length > 0) go(here.forward[0], "forward") }
    function up() { if (!bin && path !== "/") { const from = path; go(Words.folderOf(path)); wish = from } }
    /// The search was left by the way back
    signal ended()
    function addTab(at) { tabs = tabs.concat({ path: at ?? path, back: [], forward: [], view: view }); tab = tabs.length - 1; load("") }
    function takeTab(i) { hits = null; tab = i; load("") }
    /// False where it was the only one
    function dropTab(i) {
        if (tabs.length < 2) return false
        const at = tab > i || tab === tabs.length - 1 ? tab - 1 : tab, all = tabs.filter((_, n) => n !== i)
        tab = 0; tabs = all; tab = Math.max(0, at); load("")
        return true
    }

    // What lies there

    property var entries: []
    property var hits: null
    /// All that was found and what became of it, also what is not there at the moment: it can come back
    property var sought: []
    /// The hits are what a snapshot still has of this folder, and not a search
    property bool past: false
    onHitsChanged: if (hits === null) past = false
    property bool whole: true
    property bool loading: false
    property string wrong: ""
    property var marks: ({})
    property string branch: ""
    property var weights: ({})
    property bool hidden: false
    property string filter: ""
    property string by: "name"
    property bool down: false
    /// What is to be chosen once it is there
    property string wish: ""

    readonly property var rows: {
        const asked = filter.toLowerCase(), all = hits ?? entries
        const some = all.filter(e => (!request || request.fits(e)) && (hidden || hits || !e.name.startsWith(".")) && (asked === "" || e.name.toLowerCase().includes(asked)))
        return hits ? some : Words.order(some, by, down, by === "size" ? heavy : null)
    }
    /// What a thing weighs. That of a folder comes after it, as it is counted
    function heavy(e) { return e.folder ? weights[e.path] ?? null : e.size }
    readonly property real heaviest: by === "size" ? rows.reduce((m, e) => Math.max(m, heavy(e) ?? 0), 1) : 1
    // The list and the tiles have a line for each row and look up by its number what stands there. So no line is made
    // anew when the order or the folder changes, and ten thousand of them are there as fast as ten
    ListModel { id: lines }
    property var had: []
    readonly property var none: ({ name: "", path: "", folder: false, kind: "other", size: null, holds: null, time: 0, link: null })
    onRowsChanged: {
        const more = rows.length - lines.count
        if (more > 0) lines.append(Array.from({ length: more }, () => ({ any: 0 })))
        else if (more < 0) lines.remove(rows.length, -more)
        const was = had
        had = rows
        // The keys stay on the thing they stood on, wherever it is now, or go to the next one that is left
        if (at < 0 || rows[at]?.path === stands) return
        let n = rows.findIndex(e => e.path === stands)
        if (n < 0) {
            const there = Words.among(rows.map(e => e.path)), next = was.slice(at).find(e => there[e.path])
            n = next ? rows.findIndex(e => e.path === next.path) : rows.length - 1
        }
        from = at = n
        stands = rows[n]?.path ?? ""
    }
    function load(keep) {
        const at = path
        filter = ""; chosen = []; wish = keep ?? ""; marks = {}; branch = ""; weights = {}; counted = {}; loading = true; wrong = ""
        read(at, true)
    }
    function refresh() {
        if (hits === null) return read(path, false)
        if (past) return recall()
        // Of what was found, what is still there or there again, and what one of them is called now
        if (wish !== "" && !sought.some(e => e.path === wish)) sought.splice(sought.findIndex(e => e.path === current?.path) + 1, 0, { path: wish })
        const had = hits
        store.ask({ do: "entries", paths: sought.map(e => e.path) }, got => {
            if (hits !== had) return
            const lines = {}
            for (const e of sought) lines[e.path] = e.line
            hits = got.map(e => Object.assign(e, { line: lines[e.path] }))
            settle()
        })
    }
    /// After something has changed: the keys stand on what was wished for, and only what is there stays chosen
    function settle() {
        const n = wish === "" ? -1 : rows.findIndex(e => e.path === wish)
        if (n >= 0) { point(n); wish = "" }
        if (chosen.length === 0) return
        const there = Words.among(rows.map(e => e.path)), left = chosen.filter(p => there[p])
        // The next one takes the place of what is gone
        if (left.length === 0) point(at)
        else if (left.length < chosen.length) chosen = left
    }
    function read(at, fresh) {
        store.ask(bin ? { do: "trashed" } : { do: "list", path: at, pane: name }, got => {
            if (path !== at) return
            loading = false
            wrong = ""
            entries = Words.ranked(got.entries)
            // What it was narrowed to is gone: the rest is of more use than an empty folder
            if (!fresh && filter !== "" && rows.length === 0) filter = ""
            if (fresh) { const n = Math.max(0, rows.findIndex(e => e.path === wish)); sheet.positionViewAtBeginning(); point(rows.length > 0 && !folders ? n : -1); wish = "" }
            else settle()
            if (fresh && shown.length > 0) present()
            if (bin) return
            store.ask({ do: "git", path: at }, git => { if (path === at) { marks = git?.marks ?? {}; branch = git?.branch ?? "" } })
            if (at !== "/" ) store.ask({ do: "sizes", path: at, pane: name })
        }, error => { if (path !== at) return; loading = false; entries = []; if (lenient && here.back.length === 0 && at !== store.home) go(store.home); else wrong = error })
    }
    /// Chooses what the window was opened for
    function present() {
        const all = shown.map(p => entries.find(e => e.path === p)).filter(e => e), first = shown[0]
        shown = []
        if (all.some(e => e.name.startsWith("."))) hidden = true
        if (all.length === 0) return said(Words.nameOf(first) + " is not there any more", null)
        point(rows.findIndex(e => e.path === all[0].path))
        chosen = all.map(e => e.path)
        if (looks && all[0].path === first) peek(all[0])
    }
    function search(words, inside) {
        if (words === "") { if (hits !== null) { hits = null; load("") } return }
        const at = bin ? store.home : path
        loading = true; past = false
        store.ask({ do: "find", path: at, words: words, inside: inside }, got => { if (!got) return; loading = false; filter = ""; chosen = []; hits = got.hits; sought = got.hits; whole = got.whole; point(rows.length > 0 ? 0 : -1) })
    }
    /// What was in here and is gone, as the snapshots of this PC still have it
    function recall() {
        const again = past, from = path
        store.ask({ do: "lost", path: from }, got => {
            if (path !== from || again !== past) return
            if (got.length === 0) {
                if (!again) return said("The snapshots have nothing more of this folder", null)
                hits = null
                return load(wish)
            }
            if (!again) { filter = ""; chosen = []; whole = true }
            hits = Words.order(Words.ranked(got), "time", false)
            past = true
            if (again) settle(); else point(0)
        })
    }
    /// The sizes of folders come one after the other, and are shown a few times in a second
    property var counted: ({})
    Timer { id: counting; interval: 250; onTriggered: { root.weights = Object.assign({}, root.weights, root.counted); root.counted = {} } }
    Connections {
        target: root.store
        function onChanged(pane, path) { if (pane === root.name && path === root.path) root.refresh() }
        function onMeasured(pane, path, size) { if (pane === root.name) { root.counted[path] = size; if (!counting.running) counting.start() } }
    }
    // From here on it goes its own way, wherever `start` came from: that may be the other side
    Component.onCompleted: { tabs = tabs.slice(); load("") }

    // What is chosen: paths, the last one is where the keys stand

    property var chosen: []
    property int at: -1
    property string stands: ""
    /// Where Shift began
    property int from: -1
    /// The same, to be asked by every line
    readonly property var picked: Words.among(chosen)
    readonly property var things: chosen.length === 0 ? [] : rows.filter(e => picked[e.path])
    readonly property var current: at >= 0 && at < rows.length ? rows[at] : null
    readonly property Item sheet: view === "list" ? list : grid
    /// The person chose something, with the pointer or the keys. What is chosen as a folder opens does not say so
    signal chose()
    /// The pointer chose it: the keys go on from there
    function press(i, how) { forceActiveFocus(); point(i, how); chose() }
    function point(i, how) {
        if (i < 0 || rows.length === 0) { at = -1; chosen = []; return }
        i = Math.max(0, Math.min(rows.length - 1, i))
        const p = rows[i].path
        if (request && !request.request.many) how = ""
        if (how === "more") chosen = chosen.includes(p) ? chosen.filter(c => c !== p) : chosen.concat(p)
        else if (how === "until") { const a = Math.max(0, from); chosen = rows.slice(Math.min(a, i), Math.max(a, i) + 1).map(e => e.path) }
        else chosen = [p]
        if (how !== "until") from = i
        at = i; stands = p
        sight()
    }
    function sight() {
        if (at < 0) return
        sheet.positionViewAtIndex(at, ListView.Contain)
        // Of several, the bar of the window lies over the last lines
        const line = chosen.length > 1 ? sheet.itemAtIndex(Math.max(at, from)) ?? sheet.itemAtIndex(at) : null
        if (line) sheet.contentY = Math.min(sheet.itemAtIndex(at).y, Math.max(sheet.contentY, line.y + line.height + sheet.bottomMargin - sheet.height))
    }
    /// By another column, or the other way round. What was chosen one by one stays so
    function sort(key) {
        if (by === key) down = !down; else { by = key; down = false }
        sheet.positionViewAtBeginning()
        if (at >= 0 && chosen.length < 2) point(0)
    }
    /// The menu by the keyboard: beside what the keys stand on
    function menu() { const on = sheet.itemAtIndex(at); if (on && things.length > 0) does.popup(on, 60, Math.min(on.height, 34)); else floor.popup(stage, air, Theme.space4) }
    function all() { if (!request || request.request.many) chosen = rows.map(e => e.path) }
    function enter(e) {
        if (!e) return
        if (chosen.length > 1 && !bin && !past) { const all = things.filter(t => !t.folder); if (all.length > 0) return asked("enter", all) }
        if (bin) return said("Bring it back first to open it", null)
        if (e.folder) go(e.path)
        else if (past) said("Bring it back first to open it", null)
        else if (e.kind === "archive" && !request) peek(e)
        else asked("enter", [e])
    }
    function reveal(path) { wish = path; if (Words.folderOf(path) === root.path) refresh(); else { go(Words.folderOf(path)); wish = path } }

    onFilterChanged: Qt.callLater(() => { if (filter !== "") point(rows.length > 0 ? 0 : -1); else sight() })

    focus: true
    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier, alt = event.modifiers & Qt.AltModifier, shift = event.modifiers & Qt.ShiftModifier
        const across = view === "list" ? 1 : grid.columns, page = view === "list" ? Math.floor(list.height / list.each) - 1 : across * Math.max(1, Math.floor(grid.height / grid.cellHeight))
        const step = ({ [Qt.Key_Down]: across, [Qt.Key_Up]: -across, [Qt.Key_PageDown]: page, [Qt.Key_PageUp]: -page, [Qt.Key_Home]: -1e6, [Qt.Key_End]: 1e6 })[event.key] ?? (view === "tiles" ? ({ [Qt.Key_Left]: -1, [Qt.Key_Right]: 1 })[event.key] : undefined)
        event.accepted = true
        if (step !== undefined && !ctrl && !alt) { point(at < 0 ? 0 : Math.max(0, at + step), shift ? "until" : ""); return chose() }
        switch (event.key) {
        case Qt.Key_Return: case Qt.Key_Enter: if (ctrl && current?.folder) addTab(current.path); else enter(current); return
        case Qt.Key_Menu: menu(); return
        case Qt.Key_F10: if (shift) menu(); else event.accepted = false; return
        case Qt.Key_Backspace: if (filter !== "") filter = filter.slice(0, -1); else up(); return
        case Qt.Key_Escape: if (filter !== "") filter = ""; else if (chosen.length > 1) point(at); else if (hits !== null) back(); else if (request) request.cancelled(); else event.accepted = false; return
        // After letters it is a letter too, where a name goes on like that; else it looks
        case Qt.Key_Space: if (filter === "" || !rows.some(e => e.name.toLowerCase().includes(filter.toLowerCase() + " "))) { if (current) peek(current); return }
        }
        if (!ctrl && !alt && event.text.length === 1 && event.text >= " ") filter += event.text
        else event.accepted = false
    }

    // The head

    Row {
        id: arrows
        x: root.air
        anchors.verticalCenter: title.verticalCenter
        spacing: Theme.space1
        IconButton { id: prev; iconName: "chevron-left"; raised: true; focusPolicy: Qt.NoFocus; enabled: root.here.back.length > 0 || root.hits !== null; Accessible.name: "Back"; onClicked: root.back(); ToolTip { text: "Back, Alt Left"; visible: prev.hovered } }
        IconButton { id: next; visible: root.here.forward.length > 0; iconName: "chevron-right"; raised: true; focusPolicy: Qt.NoFocus; Accessible.name: "Forward"; onClicked: root.onward(); ToolTip { text: "Forward, Alt Right"; visible: next.hovered } }
    }
    Label { id: title; visible: width >= Math.min(implicitWidth, 90); anchors { left: arrows.right; leftMargin: Theme.space4 } y: Theme.space4; width: Math.min(implicitWidth, tools.x - x - Theme.space3); textStyle: "title-lg"; elide: Text.ElideRight; opacity: root.active ? 1 : 0.55; text: root.past ? "Gone from " + root.store.called(root.path) : root.hits !== null ? "Found" : root.store.called(root.path) }
    Label {
        anchors { left: title.right; leftMargin: Theme.space4; right: tools.left; rightMargin: Theme.space3; baseline: title.baseline }
        visible: width > 70
        color: Theme.textMuted
        elide: Text.ElideRight
        text: root.hits !== null ? Words.things(root.rows.length) + (root.whole ? "" : ", and more") : root.loading || root.wrong !== "" ? "" : Words.things(root.rows.length) + (root.branch !== "" ? ", on " + root.branch : "")
    }
    Row {
        id: tools
        anchors { right: parent.right; rightMargin: root.air; verticalCenter: title.verticalCenter }
        spacing: Theme.space2
        Button { anchors.verticalCenter: parent.verticalCenter; visible: (root.bin || root.past) && root.things.length > 0; text: "Bring back"; iconName: "undo-2"; onClicked: root.asked(root.bin ? "restore" : "here", root.things) }
        HoldButton { anchors.verticalCenter: parent.verticalCenter; visible: root.bin && root.rows.length > 0 && root.filter === ""; text: "Hold to empty"; done: "Empty"; onHeld: root.emptied(root.entries) }
        IconButton { id: make; visible: !root.bin && root.hits === null; iconName: "plus"; raised: true; focusPolicy: Qt.NoFocus; Accessible.name: "New, paste and more"; onClicked: floor.opened ? floor.close() : floor.popup(make, make.width - floor.width, make.height + Theme.space1); ToolTip { text: "New, paste and more"; visible: make.hovered && !floor.opened } }
        IconButton { id: kind; iconName: root.view === "list" ? "layout-grid" : "list-checks"; raised: true; focusPolicy: Qt.NoFocus; Accessible.name: root.view === "list" ? "As tiles" : "As a list"; onClicked: root.show(root.view === "list" ? "tiles" : "list"); ToolTip { text: (root.view === "list" ? "As tiles, Ctrl 2" : "As a list, Ctrl 1"); visible: kind.hovered } }
    }
    function show(view) { set({ view: view }); Qt.callLater(sight) }

    // The tabs, where there is more than one

    Row {
        id: heads
        x: root.air
        y: 80
        height: root.tabs.length > 1 ? Theme.control + Theme.space2 : 0
        visible: height > 0
        spacing: Theme.space1
        Repeater {
            model: root.tabs.length > 1 ? root.tabs : []
            ListRow {
                id: head
                required property var modelData
                required property int index
                width: Math.min(190, (root.width - 2 * root.air) / root.tabs.length - Theme.space1)
                text: root.store.called(modelData.path)
                iconName: "folder"
                selected: index === root.tab
                focusPolicy: Qt.NoFocus
                rightPadding: Theme.control
                onClicked: root.takeTab(index)
                TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: root.dropTab(head.index) }
                IconButton { visible: head.hovered || hovered; anchors { right: parent.right; verticalCenter: parent.verticalCenter } focusPolicy: Qt.NoFocus; iconName: "x"; Accessible.name: "Close the tab"; onClicked: root.dropTab(head.index) }
            }
        }
    }

    // The way to it. A press beside it, or Ctrl L, makes a field of it

    property bool writes: false
    function write() { writes = true }
    Item {
        id: way
        x: root.air
        y: heads.y + heads.height
        width: root.width - 2 * root.air
        height: Theme.control
        // From the home, or from the drive it lies on
        readonly property string origin: root.bin || Words.lies(root.path, root.store.home) ? (root.bin ? root.path : root.store.home) : root.store.drive(root.path)?.path ?? "/"
        readonly property var parts: root.path.slice(origin.length).split("/").filter(p => p !== "")
        // look: pointer because Ctrl L does the same
        MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onClicked: root.write() }
        Crumbs {
            visible: !root.writes
            width: Math.min(implicitWidth, parent.width - sieve.width - Theme.space5)
            anchors.verticalCenter: parent.verticalCenter
            model: [root.store.called(way.origin)].concat(way.parts.map(Words.nameOf))
            onActivated: i => root.go(way.parts.slice(0, i).reduce(Words.join, way.origin))
        }
        Loader {
            active: root.writes
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            sourceComponent: TextField {
                id: field
                /// The names that fit, and which of them Tab has put in
                property var fits: []
                property int fit: -1
                property bool own: false
                property bool held: false
                text: Words.short(root.path, root.store.home)
                function real() { return text.replace(/^~/, root.store.home).replace(/(.)\/+$/, "$1") }
                Component.onCompleted: Qt.callLater(() => { field.field.forceActiveFocus(Qt.ShortcutFocusReason); field.field.selectAll() })
                onTextChanged: if (!own) { fits = []; fit = -1 }
                onAccepted: { root.go(real()); root.writes = false; root.forceActiveFocus() }
                Keys.onEscapePressed: { root.writes = false; root.forceActiveFocus() }
                Keys.onTabPressed: {
                    const put = i => { own = true; fit = i; text = Words.short(fits[i], root.store.home) + "/"; own = false }
                    if (fits.length > 0) return put((fit + 1) % fits.length)
                    const typed = text.replace(/^~/, root.store.home), folder = typed.slice(0, typed.lastIndexOf("/")) || "/", begin = typed.slice(typed.lastIndexOf("/") + 1).toLowerCase()
                    root.store.ask({ do: "list", path: folder }, got => { fits = got.entries.filter(e => e.folder && e.name.toLowerCase().startsWith(begin) && (begin !== "" || !e.name.startsWith("."))).map(e => e.path).sort(); if (fits.length > 0) put(0) })
                }
                Connections { target: field.field; function onActiveFocusChanged() { if (field.field.activeFocus) field.held = true; else if (field.held && root.Window.active) root.writes = false } }
            }
        }
        // What was typed to narrow the folder
        Row {
            id: sieve
            visible: root.filter !== "" && !root.writes
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.space1
            Icon { name: "search"; anchors.verticalCenter: parent.verticalCenter; color: Theme.accentText }
            Label { text: root.filter; color: Theme.accentText; anchors.verticalCenter: parent.verticalCenter }
            IconButton { iconName: "x"; focusPolicy: Qt.NoFocus; Accessible.name: "Show all"; onClicked: root.filter = "" }
        }
    }

    // What the list says over its columns; a press sorts by it

    readonly property real wideTime: 150
    readonly property real wideSize: slim ? 0 : 96
    readonly property bool roomy: width > 560
    /// Half of a small window: the names need all of it
    readonly property bool slim: width < 320
    Item {
        id: legend
        x: root.air
        y: way.y + way.height + Theme.space1
        width: root.width - 2 * root.air
        height: root.view === "list" && root.rows.length > 0 && root.hits === null ? 30 : Theme.space2
        component Sorter: T.AbstractButton {
            id: sorter
            property string key
            property bool ends: false
            visible: parent.height > 20 && root.hits === null
            height: 30
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: root.sort(key)
            contentItem: Item {
                Label { id: word; anchors { right: sorter.ends ? parent.right : undefined; left: sorter.ends ? undefined : parent.left; verticalCenter: parent.verticalCenter } text: sorter.text; textStyle: "caption"; color: sorter.hovered || root.by === sorter.key ? Theme.text : Theme.textMuted }
                Icon { visible: root.by === sorter.key; size: 13; name: "chevron-down"; rotation: root.down ? 180 : 0; color: Theme.textMuted; anchors { verticalCenter: parent.verticalCenter; right: sorter.ends ? word.left : undefined; left: sorter.ends ? undefined : word.right; margins: Theme.space1 } }
            }
        }
        Sorter { x: Theme.space3; text: "Name"; key: "name"; width: 120 }
        Sorter { visible: root.roomy && root.hits === null && parent.height > 20; x: parent.width - Theme.space3 - root.wideSize - root.wideTime; width: root.wideTime; text: "Changed"; key: "time" }
        Sorter { visible: !root.slim && root.hits === null && parent.height > 20; x: parent.width - Theme.space3 - root.wideSize; width: root.wideSize; text: "Size"; key: "size"; ends: true }
    }

    // What lies in it

    readonly property bool several: chosen.length > 1
    function marked(e) { return root.hits === null ? root.marks[e.name] ?? "" : "" }

    /// What lies under the pointer and would go with it
    property Item carrier: null

    component Thing: T.AbstractButton {
        id: thing
        required property int index
        readonly property var modelData: root.rows[index] ?? root.none
        readonly property bool on: !!root.picked[modelData.path]
        readonly property bool cut: !!root.store.clip?.cut && root.store.clip.paths.includes(modelData.path)
        readonly property alias aimed: into.containsDrag
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        opacity: cut || pull.active ? 0.45 : modelData.name.startsWith(".") ? 0.7 : 1
        Accessible.name: modelData.name
        // A press chooses, two open: the first press must not carry one away
        onPressed: root.forceActiveFocus()
        TapHandler {
            acceptedModifiers: Qt.NoModifier
            onTapped: (point, button) => { root.press(thing.index); if (tapCount === 2) root.enter(thing.modelData) }
        }
        TapHandler { acceptedModifiers: Qt.ControlModifier; onTapped: root.press(thing.index, "more") }
        TapHandler { acceptedModifiers: Qt.ShiftModifier; onTapped: root.press(thing.index, "until") }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.forceActiveFocus(); if (!thing.on) root.point(thing.index); does.popup() } }
        TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: if (thing.modelData.folder) root.addTab(thing.modelData.path) }
        /// Whether something is carried away from this place; beside it the frame begins
        property real grip: width
        HoverHandler { id: under }
        readonly property bool carries: !root.bin && !root.past && under.hovered && (on || under.point.position.x <= grip)
        onCarriesChanged: if (carries) root.carrier = thing; else if (root.carrier === thing) root.carrier = null
        DragHandler {
            id: pull
            target: null
            property bool ended: false
            enabled: !ended && (thing.carries || active)
            // What goes along is written down only now: of many things that takes a moment
            onActiveChanged: {
                if (active) {
                    if (!thing.on) root.point(thing.index)
                    thing.Drag.mimeData = { "text/uri-list": root.chosen.map(Words.url).join("\r\n") }
                }
                thing.Drag.active = active
            }
        }
        Drag.dragType: Drag.Automatic
        // The button was let go elsewhere, which the handler does not hear of
        Drag.onDragFinished: { pull.ended = true; pull.ended = false }
        // Moved within the window, copied with Ctrl
        Drag.proposedAction: Qt.MoveAction
        Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
        DropArea { id: into; enabled: thing.modelData.folder && !thing.on && !root.bin; anchors.fill: parent; keys: ["text/uri-list"]; onDropped: drop => { root.took(drop, thing.modelData.path) } }
    }
    // Whatever is pressed in it makes it the side the keys and the list at the left are for
    Item { anchors.fill: parent; z: 2; PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) root.used() } }
    signal dropped(var paths, string to, bool copies)
    function took(drop, to) { dropped(drop.urls.map(Words.local), to, drop.proposedAction === Qt.CopyAction); drop.accept() }

    Item {
        id: stage
        anchors { left: parent.left; right: parent.right; top: legend.bottom; bottom: parent.bottom }
        DropArea { id: ground; enabled: !root.bin && root.hits === null; anchors.fill: parent; keys: ["text/uri-list"]; onDropped: drop => root.took(drop, root.path) }
        // Also told of what a row or a tile has taken already
        function bare(p) { const at = stage.mapToItem(root.sheet.contentItem, p.x, p.y); return !root.sheet.itemAt(at.x, at.y) }
        // look: pointer because it is the bare ground, and Escape does the same
        TapHandler { onTapped: point => { if (!stage.bare(point.position)) return; root.forceActiveFocus(); root.chosen = [] } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (!stage.bare(point.position)) return; root.forceActiveFocus(); root.chosen = []; floor.popup() } }

        FilesBand {
            id: band
            blocked: root.carrier !== null
            z: 1
            sheet: root.sheet
            count: root.rows.length
            columns: root.view === "list" ? 1 : grid.columns
            wide: root.view === "list" ? list.width : grid.cellWidth
            tall: root.view === "list" ? list.each : grid.cellHeight
            gap: root.view === "list" ? 0 : Theme.space3
            property var before: []
            onBegun: more => { root.forceActiveFocus(); before = more ? root.chosen : [] }
            onSwept: picked => {
                if (root.request && !root.request.request.many) return
                const now = picked.map(i => root.rows[i].path)
                root.chosen = before.filter(p => !now.includes(p)).concat(now)
                if (picked.length > 0) { root.at = picked[picked.length - 1]; root.from = picked[0] }
            }
        }

        ListView {
            id: list
            readonly property int each: root.hits !== null ? 54 : Theme.control + Theme.lineBold
            visible: root.view === "list"
            anchors { fill: parent; leftMargin: root.air; rightMargin: root.air }
            bottomMargin: Theme.space7 + Theme.space5
            clip: true
            model: root.view === "list" ? lines : null
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            // The mouse carries files and pulls the frame; the wheel and a finger scroll
            acceptedButtons: Qt.NoButton
            interactive: contentHeight + bottomMargin > height
            T.ScrollBar.vertical: ScrollBar { parent: stage; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } }
            delegate: Thing {
                id: row
                width: list.width
                height: list.each
                grip: word.x + word.width + Theme.space3
                readonly property var weight: root.heavy(modelData)
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: row.on ? Theme.chosen : row.hovered ? Theme.rowOver : "transparent"
                    Lit { visible: row.on || row.aimed; radius: Theme.radiusMd; lies: row.aimed ? 2.4 : 1.7; dust: 1.2; answers: false; ink: LightFall.glow }
                    Echo { radius: parent.radius }
                }
                contentItem: Item {
                    FilesFace { id: face; x: Theme.space3 - 3; width: 26; height: 26; anchors.verticalCenter: parent.verticalCenter; mini: true; of: row.modelData; store: root.store }
                    Label { id: word; x: face.x + face.width + Theme.space3; y: root.hits !== null ? 6 : (parent.height - height) / 2; width: Math.min(implicitWidth, (root.roomy ? time.x : size.x) - x - Theme.space3 - (sign.visible ? sign.width + Theme.space2 : 0)); text: row.modelData.name; elide: Text.ElideMiddle }
                    Label { visible: root.hits !== null; x: word.x; y: 27; width: (root.roomy ? time.x : size.x) - x - Theme.space3; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight; text: root.past ? "Last seen " + Words.within(row.modelData.seen ?? 0) : Words.short(Words.folderOf(row.modelData.path), root.store.home) + (row.modelData.line ? ", line " + row.modelData.line.number + ": " + row.modelData.line.text : "") }
                    Label { id: sign; visible: text !== ""; anchors { left: word.right; leftMargin: Theme.space2; baseline: word.baseline } text: root.marked(row.modelData); textStyle: "caption"; color: text === "new" ? Theme.success : Theme.accentText }
                    Label { id: time; visible: root.roomy; x: size.x - root.wideTime; anchors.verticalCenter: parent.verticalCenter; width: root.wideTime - Theme.space3; text: root.bin && row.modelData.gone ? Words.when(new Date(row.modelData.gone).getTime() / 1000) : Words.when(row.modelData.time); color: Theme.textMuted; elide: Text.ElideRight }
                    Label { id: size; visible: !root.slim; x: parent.width - Theme.space3 - root.wideSize; anchors.verticalCenter: parent.verticalCenter; width: root.wideSize; horizontalAlignment: Text.AlignRight; color: Theme.textMuted; text: row.weight !== null ? Words.size(row.weight) : row.modelData.holds !== null ? Words.things(row.modelData.holds) : row.modelData.folder ? "No right to it" : "" }
                    // How heavy it is beside the heaviest
                    Rectangle { visible: size.visible && root.by === "size" && row.weight !== null; anchors { right: size.right; bottom: parent.bottom; bottomMargin: Theme.space1 } height: Theme.lineBold; radius: 1; width: Math.max(2, root.wideSize * (row.weight ?? 0) / root.heaviest); color: Theme.accentText; opacity: 0.7 }
                }
            }
        }

        GridView {
            id: grid
            readonly property real room: width - Theme.space1
            readonly property int columns: Math.max(1, Math.floor(room / 208))
            visible: root.view === "tiles"
            anchors { fill: parent; leftMargin: root.air; rightMargin: root.air - Theme.space3 }
            bottomMargin: Theme.space7 + Theme.space5
            topMargin: Theme.space1
            clip: true
            cellWidth: Math.floor(room / columns)
            cellHeight: Math.round((cellWidth - Theme.space3) * 0.64) + 58 + Theme.space3
            model: root.view === "tiles" ? lines : null
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            acceptedButtons: Qt.NoButton
            cacheBuffer: 400
            T.ScrollBar.vertical: ScrollBar { parent: stage; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } }
            delegate: Thing {
                id: tile
                width: grid.cellWidth - Theme.space3
                height: grid.cellHeight - Theme.space3
                background: FilesCard {
                    glass: root.glass
                    moved: grid.contentY
                    Rectangle { anchors.fill: parent; radius: Theme.radiusLg; color: tile.on ? Theme.chosen : tile.hovered ? Theme.rowOver : "transparent" }
                    Lit { visible: tile.on || tile.aimed; radius: Theme.radiusLg; lies: 1.8; dust: 1; answers: false; ink: LightFall.glow }
                }
                contentItem: Item {
                    Item {
                        x: 5; y: 5; width: parent.width - 10; height: parent.height - 63
                        FilesFace { anchors.fill: parent; of: tile.modelData; store: root.store; layer.enabled: true; layer.effect: FilesRound { } }
                    }
                    Rectangle {
                        id: end
                        visible: !tile.modelData.folder && Words.ending(tile.modelData.name).length > 0 && Words.ending(tile.modelData.name).length < 6
                        x: Theme.space3; y: parent.height - 58 + (58 - height) / 2
                        width: Math.max(36, ending.implicitWidth + 12); height: 23; radius: Theme.radiusSm
                        color: Words.colours[tile.modelData.kind] ?? Words.colours.other
                        // look: colour, capitals, size because it is a sign one knows a kind by, on a colour of its own
                        Label { id: ending; anchors.centerIn: parent; text: Words.ending(tile.modelData.name).toUpperCase(); color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                    }
                    Column {
                        anchors { left: end.visible ? end.right : parent.left; leftMargin: Theme.space3; right: parent.right; rightMargin: Theme.space3 }
                        y: parent.height - 58 + (58 - height) / 2
                        Label { width: parent.width; text: tile.modelData.name; textStyle: "label"; elide: Text.ElideMiddle }
                        Label { width: parent.width; textStyle: "caption"; elide: Text.ElideRight; color: root.marked(tile.modelData) !== "" ? Theme.accentText : Theme.textMuted; text: root.marked(tile.modelData) || (!tile.modelData.folder ? Words.size(tile.modelData.size) : tile.modelData.holds !== null ? Words.things(tile.modelData.holds) : "No right to it") }
                    }
                }
            }
        }

        EmptyState {
            visible: !root.loading && root.rows.length === 0
            x: (parent.width - width) / 2; y: 120
            title: root.wrong !== "" ? root.wrong + "." : root.filter !== "" ? "Nothing here has " + root.filter + " in its name." : root.hits !== null ? "Nothing was found." : root.bin ? "The trash is empty." : "Nothing is in here yet."
            text: root.wrong !== "" ? "" : root.filter !== "" ? "Escape shows everything again. Ctrl F also looks in the folders below." : root.hits !== null ? "Try fewer words, or start from a folder further up." : root.bin ? "" : "Pull files into it, or make a folder with Ctrl Shift N."
        }
        Lit { visible: ground.containsDrag; anchors.margins: Theme.space2; radius: Theme.radiusLg; lies: 2; answers: false }
    }

    Menu {
        id: does
        width: 264
        readonly property var of: root.things
        readonly property bool one: of.length === 1
        readonly property bool plain: !root.bin && !root.past
        // What is not there is not enabled either, or the arrow keys would stop at it unseen
        component Entry: MenuItem { property bool there: true; visible: there; enabled: there; height: visible ? implicitHeight : 0 }
        Entry { there: does.plain; enabled: there && does.one; text: "Open"; iconName: "arrow-up-right"; shortcut: "Return"; onTriggered: root.enter(root.current) }
        Entry { there: does.plain && does.one && does.of[0].folder; text: "Open in a new tab"; iconName: "plus"; shortcut: "Ctrl Return"; onTriggered: root.addTab(root.current.path) }
        Entry { there: does.one && !does.of[0].folder; text: "Look at it"; iconName: "eye"; shortcut: "Space"; onTriggered: root.peek(root.current) }
        Entry { there: does.plain && does.one && !does.of[0].folder && !root.request; text: "Open with"; iconName: "app-window"; onTriggered: root.asked("with", root.things) }
        Entry { there: does.plain && does.one && !root.request && !!Quickshell.env("FILES_EDITOR") && (does.of[0].folder || ["text", "code"].includes(does.of[0].kind)); text: "Open in Code"; iconName: "square-terminal"; onTriggered: root.asked("edit", root.things) }
        Entry { there: root.past; text: "Bring back"; iconName: "undo-2"; onTriggered: root.asked("here", root.things) }
        Entry { there: root.bin; text: "Bring back"; iconName: "undo-2"; onTriggered: root.asked("restore", root.things) }
        MenuSeparator { visible: does.plain; height: visible ? implicitHeight : 0 }
        Entry { there: does.plain; text: "Cut"; iconName: "crop"; shortcut: "Ctrl X"; onTriggered: root.asked("cut", root.things) }
        Entry { there: does.plain; text: "Copy"; iconName: "copy"; shortcut: "Ctrl C"; onTriggered: root.asked("copy", root.things) }
        Entry { there: does.plain; text: does.one ? "Rename" : "Rename them all"; iconName: "pencil"; shortcut: "F2"; onTriggered: Qt.callLater(() => root.asked("rename", root.things)) }
        Entry { there: does.plain && does.of.some(e => e.kind === "archive"); text: "Unpack here"; iconName: "package"; onTriggered: root.asked("unpack", root.things.filter(e => e.kind === "archive")) }
        Entry { there: does.plain; text: "Pack"; iconName: "archive"; onTriggered: Qt.callLater(() => root.asked("pack", root.things)) }
        Entry { there: does.plain && !!Quickshell.env("FILES_PHONE") && does.of.every(e => !e.folder); text: "Send to the phone"; iconName: "smartphone"; onTriggered: root.asked("phone", root.things) }
        Entry { there: does.plain && !!Quickshell.env("FILES_ASSISTANT") && does.of.every(e => !e.folder); text: "Give to " + (Quickshell.env("STRIX_ASSISTANT") || "the assistant"); iconName: "top-hat"; onTriggered: root.asked("assistant", root.things) }
        Entry { there: does.plain && does.one; text: "Copy its path"; iconName: "clipboard"; shortcut: "Ctrl Shift C"; onTriggered: root.asked("path", root.things) }
        Entry { there: does.plain && does.one && does.of[0].folder; text: "Pin at the left"; iconName: "pin"; shortcut: "Ctrl D"; onTriggered: root.pinned(root.current.path) }
        Entry { there: root.hits !== null && does.one; text: "Show in its folder"; iconName: "folder"; onTriggered: { const p = root.current.path; root.ended(); root.hits = null; root.reveal(p) } }
        MenuSeparator { visible: does.plain; height: visible ? implicitHeight : 0 }
        Entry { there: does.plain; text: "To the trash"; iconName: "trash-2"; danger: true; shortcut: "Delete"; onTriggered: root.asked("trash", root.things) }
        Entry { there: root.bin; text: "Delete for good"; iconName: "x"; danger: true; onTriggered: Qt.callLater(() => root.asked("erase", root.things)) }
    }
    Menu {
        id: floor
        width: 284
        MenuItem { enabled: !root.bin; text: "New folder"; iconName: "plus"; shortcut: "Ctrl Shift N"; onTriggered: Qt.callLater(() => root.asked("folder", [])) }
        MenuItem { enabled: !root.bin && root.hits === null; text: "New file"; iconName: "file"; onTriggered: Qt.callLater(() => root.asked("file", [])) }
        MenuItem { enabled: !root.bin && root.hits === null; text: "Paste"; iconName: "clipboard"; shortcut: "Ctrl V"; onTriggered: root.asked("paste", []) }
        MenuItem { enabled: !root.bin; text: "Terminal here"; iconName: "square-terminal"; shortcut: "F4"; onTriggered: root.asked("terminal", []) }
        MenuItem { enabled: !root.bin && root.hits === null && root.path.startsWith("/home/"); text: "What was here before"; iconName: "history"; onTriggered: root.recall() }
        MenuItem { enabled: !root.bin; text: "Pin at the left"; iconName: "pin"; onTriggered: root.pinned(root.path) }
        MenuSeparator { }
        MenuItem { text: root.hidden ? "Hide what begins with a dot" : "Show hidden files"; iconName: root.hidden ? "eye-off" : "eye"; shortcut: "Ctrl H"; onTriggered: root.hidden = !root.hidden }
    }
}
