// Search (Search in StrixUI): one field for apps, actions and settings, centred near the top over
// the dimmed desktop. The search service answers over its socket (Backend "search").
// An empty field is the system menu; Enter on a group opens it, Backspace on an empty field goes
// back up. Up and Down move, Enter starts, Esc clears, goes back up and closes last. An app with actions
// of its own (Steam: Store, Library) starts with Enter; Tab opens its actions.
// Nothing scrolls: what is typed finds the ten best, in one column. A group stands in as many rows as
// the screen has room for below the field, and in up to three columns side by side when there are
// more; the panel widens for them. What still does not fit is counted under them.
//
// When nothing is found, a row offers the web, and one under it the assistant, where there is one. Taking it grows the panel into the
// window of the browser: the field stays where the hand is and becomes the address, the tabs come
// in at its left and the page takes the place of the results. The browser (Zen) is asked for the
// page at the same moment; when the panel stands where a window stands and the browser has one,
// the panel gives way to it.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    /// The group shown, with the titles on the way there
    property var trail: []
    property var results: []
    /// A calculation typed into the field and what it comes to ({ text, value }), else null. It
    /// stands above the results and is what Enter takes (selected is -1) until Down leaves it
    property var answer: null
    property int selected: 0

    /// 1 when the last move went into a group, -1 back out: the list slides in from that side
    property int direction: 0

    /// Nothing found for what was typed: the web is offered
    readonly property bool web: input.text !== "" && root.results.length === 0 && root.answer === null
    /// Then the assistant may be asked as well: the second row, and whether it is the chosen one
    readonly property bool asks: root.web && Butler.on && Butler.chat
    property bool asking: false
    onAsksChanged: root.asking = false
    /// The panel is on its way to being the browser window, and what was searched for
    property bool browsing: false
    property string page: ""
    /// From the search panel (0) to the browser window (1): every measure of the panel follows it
    property real grown: browsing ? 1 : 0
    Behavior on grown {
        enabled: presence.present
        NumberAnimation { duration: Theme.durReveal; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
    }
    function mix(from, to) { return from + (to - from) * root.grown }

    /// The browser has a window: one that was open already, or the one it opens now
    property bool arrived: false
    /// Asks the browser for what was typed, an address as it is and words as a search, while
    /// the panel grows to where its window stands
    function browse(text) {
        root.page = text
        root.arrived = ToplevelManager.toplevels.values.some(window => (window.appId || "").startsWith("zen"))
        root.browsing = true
        const address = /^([a-z][a-z0-9+.-]*:\/\/\S+|localhost(:\d+)?(\/\S*)?|[^\s\/]+\.[^\s\/]+(\/\S*)?)$/i.test(text.trim())
        Quickshell.execDetached(["uwsm", "app", "--", "zen-beta"].concat(address ? [text.trim()] : ["--search", text]))
    }
    // Arrived: the window of the browser takes the focus and the panel leaves. A browser that
    // had to start is waited for, but not for ever
    function hand() {
        if (!root.browsing || root.grown < 1 || !root.arrived) return
        Hyprland.dispatch("hl.dsp.focus({ window = \"class:^zen\" })")
        handover.restart()
    }
    onGrownChanged: {
        root.hand()
        if (root.grown === 1 && root.browsing && !root.arrived) patience.restart()
    }
    onArrivedChanged: root.hand()
    Timer { id: handover; interval: 400; onTriggered: if (root.browsing) root.open = false }
    Timer { id: patience; interval: 8000; onTriggered: if (root.browsing) root.open = false }
    Connections {
        target: Hyprland
        enabled: root.browsing
        function onRawEvent(event) {
            // openwindow: address, workspace, class, title
            if (event.name === "openwindow" && event.data.split(",")[2].startsWith("zen")) root.arrived = true
        }
    }

    /// How deep it was opened: Escape goes back as far as there
    property int base: 0
    /// Out of the group shown, into the one it was opened from
    function up() {
        root.trail = root.trail.slice(0, -1)
        root.direction = -1
        root.refresh("")
    }

    function show(scope) {
        root.trail = scope ? [{ id: scope, title: "" }] : []
        root.base = root.trail.length
        root.direction = 0
        // What stood there from the last time comes in anew
        root.results = []
        root.open = true
        root.refresh("")
    }

    function refresh(text) {
        const scope = root.trail.length ? root.trail[root.trail.length - 1].id : null
        const params = scope ? { scope: scope } : {}
        if (text !== "") {
            params.text = text
            params.limit = 10
        }
        search.call(text !== "" ? "query" : "browse", params, r => {
            root.results = (r && r.results) || []
            root.answer = (r && r.answer) || null
            root.selected = root.answer ? -1 : 0
            if (root.direction !== 0) slide.restart()
        })
    }

    /// Enter: the answer of a calculation goes to the clipboard, a result is run
    function accept() {
        if (root.browsing) {
            return
        } else if (root.asks && root.asking) {
            Butler.ask(input.text)
            root.open = false
        } else if (root.web) {
            root.browse(input.text)
        } else if (root.answer && root.selected === -1) {
            // fend marks a rounded value; the number is what is wanted in the clipboard
            const value = root.answer.value.replace(/^approx\. /, "")
            Quickshell.execDetached(["wl-copy", "--", value])
            Sounds.play("copy")
            Pill.say("clipboard", "Copied " + value)
            root.open = false
        } else {
            root.activate(root.results[root.selected])
        }
    }

    function activate(hit, inside) {
        if (!hit) return
        // What ends the session asks first, where the session is ended (SessionPanel)
        const ends = ["action:log-out", "action:restart", "action:shut-down"].indexOf(hit.id) >= 0
        if (ends) {
            root.open = false
            Popups.ask(hit.id.slice("action:".length))
            return
        }
        search.call("activate", { id: hit.id, inside: !!inside }, r => {
            if (r && r.enter) {
                root.trail = root.trail.concat([{ id: hit.id, title: hit.title }])
                root.direction = 1
                input.text = ""
                root.refresh("")
            } else {
                root.open = false
            }
        })
    }

    Backend {
        id: search
        service: "search"
        onFailed: (method, message) => console.warn("Strix search: " + method + ": " + message)
        // It came (back) while the panel is open: what was typed is asked once more
        onConnectedChanged: if (connected && root.open && !root.browsing) root.refresh(input.text)
    }
    /// The service has not answered for a while: said, so an empty panel is not taken for a result
    property bool away: false
    Timer {
        interval: 1000
        running: root.open && !search.connected
        onTriggered: root.away = true
    }
    Connections {
        target: search
        function onConnectedChanged() { if (search.connected) root.away = false }
    }

    IpcHandler {
        target: "search"
        function toggle(): void { if (root.open) root.open = false; else root.show(null) }
        function open(scope: string): void { root.show(scope) }
        function apps(): void { root.show("menu:apps") }
        function text(): string { return input.text }
        function isOpen(): bool { return root.open }
        function ready(): bool { return root.open && input.field.activeFocus }
    }

    onOpenChanged: {
        if (!open) { input.text = ""; root.trail = [] }
    }

    // Opening and closing: the panel drops 8px into place from 97% while the scrim fades
    Presence {
        id: presence
        open: root.open
        // Opened again, it is the search
        onPresentChanged: if (!present) root.browsing = false
    }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-search"
        WlrLayershell.layer: WlrLayer.Overlay
        // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        // The browser is a window among the others: the desktop comes back to full light
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown * (1 - root.grown))

        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Surface {
            id: panel
            // Search is cut in from where it comes from, the top, like an engraving; what stands on it follows the pointer
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) panel.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            // The search: 780 wide, near the top. The browser: where a tiled window stands, a
            // gap of two steps from the bar and the edges of the screen
            readonly property int gap: 2 * Theme.space1
            /// Where the words of the field and of every row begin
            readonly property real edge: root.mix(20, 0)
            /// The strip of the browser's tabs and the height of its rows
            readonly property int side: 264
            readonly property int row: Theme.control + Theme.space2 - Theme.lineBold
            /// As wide as its columns of results need, no wider than the screen allows
            property real searchWidth: Math.min(parent.width - 2 * Theme.space7,
                Math.max(780, list.cols * 460))
            Behavior on searchWidth { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            x: root.mix((parent.width - searchWidth) / 2, gap)
            y: root.mix(parent.height * 0.17, Theme.barHeight + gap)
            width: root.mix(searchWidth, parent.width - 2 * gap)
            height: root.mix(column.implicitHeight + Theme.space2, parent.height - Theme.barHeight - 2 * gap)

            MouseArea { anchors.fill: parent }

            // The tabs, down the left side: they open like a drawer while the panel grows
            Item {
                x: Theme.space2
                y: Theme.space2
                width: panel.side * root.grown
                height: parent.height - 2 * Theme.space2
                visible: root.grown > 0
                opacity: root.grown
                clip: true

                Column {
                    width: panel.side
                    spacing: Theme.lineBold
                    Rule { width: parent.width; height: Theme.space4 }
                    ListRow { width: parent.width; height: panel.row; iconName: "plus"; text: "New tab"; detail: "Ctrl T" }
                    ListRow {
                        width: parent.width
                        height: panel.row
                        iconName: "search"
                        text: root.page
                        selected: true
                    }
                }
            }

            Column {
                id: column
                x: (panel.side + 2 * Theme.space2) * root.grown
                y: Theme.space2 * root.grown
                width: parent.width - x - Theme.space2 * root.grown
                spacing: Theme.space2 * root.grown

                Row {
                    spacing: Theme.space3
                    width: parent.width - 2 * panel.edge
                    x: panel.edge
                    // The strip, back, forward and again come out in front of the field, as Zen has them
                    Row {
                        id: steps
                        // A picture of the browser that is about to open, not its buttons
                        Accessible.ignored: true
                        visible: root.grown > 0
                        opacity: root.grown
                        width: implicitWidth * root.grown
                        clip: true
                        spacing: Theme.space1
                        IconButton { iconName: "app-window" }
                        IconButton { iconName: "chevron-left" }
                        IconButton { iconName: "chevron-right" }
                        IconButton { iconName: "rotate-cw" }
                    }
                    Label {
                        visible: root.trail.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        textStyle: "title"
                        color: Theme.light
                        text: root.trail.map(t => t.title).filter(t => t).join(" › ")
                    }
                    SearchField {
                        id: input
                        width: parent.width - x
                        Accessible.name: "Search"
                        size: root.mix(66, Theme.control)
                        textStyle: root.grown > 0 ? "body" : "title"
                        ruled: root.grown > 0
                        KeyCaps { keys: "Esc" }
                        onTextChanged: root.refresh(text)
                        onAccepted: root.accept()
                    }
                }

                Rectangle { visible: root.grown === 0; width: parent.width; height: Theme.lineHair; color: Theme.rowLine }
                Item { visible: root.grown === 0; width: 1; height: Theme.space2 }

                // The answer to a calculation; Enter copies it
                ListRow {
                    visible: root.answer !== null && root.grown < 1
                    leftPadding: panel.edge
                    rightPadding: panel.edge
                    height: list.rowHeight
                    opacity: 1 - root.grown
                    width: parent.width
                    selected: root.selected === -1
                    iconName: "corner-down-left"
                    text: root.answer ? root.answer.value : ""
                    detail: "Enter copies"
                    onClicked: { root.selected = -1; root.accept() }
                }

                Row {
                    visible: root.away && root.grown === 0
                    leftPadding: panel.edge
                    bottomPadding: Theme.space2
                    spacing: Theme.space3 + 2
                    WaitCells { width: Theme.icon; running: parent.visible; anchors.verticalCenter: said.verticalCenter }
                    Label { id: said; color: Theme.textMuted; text: "Search is not running. Trying again; the web still works." }
                }

                // Nothing found: the web, in the browser this panel grows into
                ListRow {
                    visible: root.web && root.grown < 1
                    leftPadding: panel.edge
                    rightPadding: panel.edge
                    height: list.rowHeight
                    opacity: 1 - root.grown
                    width: parent.width
                    selected: !root.asking
                    iconName: "search"
                    text: "Search the web for \u201c" + input.text + "\u201d"
                    detail: root.asking ? "" : "Enter opens the browser"
                    onClicked: { root.asking = false; root.accept() }
                }
                // Or the assistant: the words go into the field of a new talk, and are sent only there
                ListRow {
                    visible: root.asks && root.grown === 0
                    leftPadding: panel.edge
                    rightPadding: panel.edge
                    height: list.rowHeight
                    width: parent.width
                    selected: root.asking
                    iconName: "top-hat"
                    text: "Ask " + Butler.name
                    detail: root.asking ? "Enter opens the chat" : ""
                    onClicked: { root.asking = true; root.accept() }
                }

                // The results, column by column: as many rows as fit below the field, then the next
                // column. Nothing scrolls
                Item {
                    id: list
                    readonly property int rowHeight: 46
                    /// The rows that fit between the field and the bottom of the screen
                    readonly property int fit: Math.max(4, Math.floor((overlay.height - panel.y - Theme.space7
                        - Theme.control - 4 * Theme.space2 - (root.answer || root.web ? panel.row : 0) - (root.asks ? rowHeight : 0)) / rowHeight))
                    readonly property int capacity: fit * 3
                    readonly property var shown: root.results.length > capacity ? root.results.slice(0, capacity - 1) : root.results
                    readonly property int cols: Math.min(3, Math.max(1, Math.ceil(shown.length / fit)))
                    readonly property int rows: Math.min(fit, Math.ceil(shown.length / cols))
                    readonly property real colWidth: width / cols
                    /// The results by their id, and the row of the chosen one
                    readonly property var byId: {
                        const all = {}
                        for (const hit of shown) all[hit.id] = hit
                        return all
                    }
                    property Item chosen: null
                    visible: root.grown < 1
                    opacity: 1 - root.grown
                    width: parent.width
                    height: rows * rowHeight
                    transform: Translate { id: sideways }

                    // The selection glides from hit to hit
                    Glide {
                        inset: root.grown === 0 ? Theme.space2 : 0
                        target: list.chosen
                        visible: root.selected >= 0 && !!target
                    }
                    Repeater {
                        // A result that is found again by the next letter keeps its row, so the list
                        // does not blink while one types
                        model: ScriptModel { values: list.shown; objectProp: "id" }
                        delegate: SearchRow {
                            id: row
                            required property var modelData
                            required property int index
                            x: Math.floor(index / list.rows) * list.colWidth
                            y: (index % list.rows) * list.rowHeight
                            width: list.colWidth
                            edge: panel.edge
                            height: list.rowHeight
                            // The letters it was found by change while it stays
                            hit: list.byId[modelData.id] || modelData
                            selected: index === root.selected
                            glide: true
                            onSelectedChanged: if (selected) list.chosen = row
                            Component.onCompleted: if (selected) list.chosen = row
                            onClicked: root.activate(hit)
                            // A group comes in row after row, what is found by typing at once
                            opacity: 0
                            SequentialAnimation on opacity {
                                PauseAnimation { duration: input.text === "" ? Math.max(0, Math.min(row.index, 8)) * Theme.stagger + 1 : 1 }
                                NumberAnimation { to: 1; duration: input.text === "" ? Theme.durBase : Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                            }
                        }
                    }
                    // Into a group the list comes from the right, back out from the left
                    ParallelAnimation {
                        id: slide
                        NumberAnimation { target: sideways; property: "x"; from: root.direction * 12; to: 0; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        NumberAnimation { target: list; property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    }
                }

                // What does not fit: counted, and typing narrows it
                Label {
                    visible: root.grown < 1 && root.results.length > list.shown.length
                    x: panel.edge
                    topPadding: Theme.space2
                    textStyle: "caption"
                    color: Theme.textMuted
                    text: (root.results.length - list.shown.length) + " more. Type to narrow them down."
                }
            }

            // The page takes the place of the results, under the address: what was searched for
            // stands there until the window of the browser shows the page itself
            // look: plate because it is the page of the browser that opens in its place a moment later
            Rectangle {
                x: column.x
                y: Theme.space2 + panel.row + Theme.space2
                width: column.width
                height: parent.height - y - Theme.space2
                visible: root.grown > 0
                opacity: root.grown
                radius: Theme.radiusMd
                // A well in the ground of the window
                color: Theme.alpha(Theme.text, 0.04)
                clip: true

                Column {
                    anchors.centerIn: parent
                    spacing: Theme.space2
                    Label { anchors.horizontalCenter: parent.horizontalCenter; textStyle: "title"; color: Theme.text; text: root.page }
                }
            }
        }

        Shortcut { sequence: "Down"; enabled: root.open && !root.browsing; onActivated: if (root.asks) root.asking = true; else root.selected = Math.min(root.selected + 1, list.shown.length - 1) }
        // With more than one column and nothing typed, Left and Right go to the column beside
        Shortcut { sequence: "Right"; enabled: root.open && !root.browsing && list.cols > 1 && input.text === ""; onActivated: root.selected = Math.min(root.selected + list.rows, list.shown.length - 1) }
        Shortcut { sequence: "Left"; enabled: root.open && !root.browsing && list.cols > 1 && input.text === ""; onActivated: root.selected = Math.max(root.selected - list.rows, 0) }
        Shortcut { sequence: "Up"; enabled: root.open && !root.browsing; onActivated: if (root.asks) root.asking = false; else root.selected = Math.max(root.selected - 1, root.answer ? -1 : 0) }
        // Escape clears what is typed, then goes back out of the groups it was opened into, then
        // closes; on the way to the browser it only takes the panel away, the page is loading
        WayOut {
            name: "search"
            open: root.open
            windows: [overlay]
            first: input.field
            onAsked: root.show(null)
            onDismissed: root.open = false
        }
        StepBack { when: root.open && !root.browsing && root.trail.length > root.base; onTaken: root.up() }
        StepBack { field: input.field; when: root.open && !root.browsing && input.text !== "" }
        // Into an app's actions (or a group, as Enter does)
        Shortcut {
            sequence: "Tab"
            enabled: root.open && !root.browsing && !!root.results[root.selected] && root.results[root.selected].enter
            onActivated: root.activate(root.results[root.selected], true)
        }
        Shortcut {
            sequence: "Backspace"
            enabled: root.open && !root.browsing && input.text === "" && root.trail.length > 0
            onActivated: root.up()
        }
    }
}
