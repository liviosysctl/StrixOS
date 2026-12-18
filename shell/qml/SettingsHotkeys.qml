// Settings › Hotkeys: every key of Strix in the groups of the cheat sheet, filtered, and changed
// one by one: click a key, press the new combination (Esc stops, Backspace takes the key away).
// A key of the mouse (Drag, RightDrag) takes a click with the modifiers held, in its own row.
// "Add hotkey" makes one of your own: what it does (an app or an action of Search, or a command
// line, in the terminal or not) and a name, then its keys are recorded the same way. Your own
// stand first, under "Your hotkeys", and can be removed. The search service keeps changed keys
// in ~/.config/strix/keys.json and added ones in added-keys.json, and writes keys.lua and
// added-keys.lua for Hyprland, which reloads. A key that is taken is refused with what has it.
import QtQuick
import Quickshell
import Strix
import Strix.Shell

Column {
    id: page

    property bool active: false
    /// The row Settings was opened at: "add" (Add hotkey, from Search) opens the form
    property string row: ""
    property var rows: []
    property string filter: ""
    /// The binding that waits for its new keys
    property string recording: ""
    property string error: ""
    /// The hotkey that was just added, lit for a moment
    property string marked: ""

    /// The form of a new hotkey is open
    property bool adding: false
    /// What the new one does: an app (0), an action (1) or a command line (2)
    readonly property int kind: kinds.currentIndex
    /// The entry of Search it opens, for an app or an action
    property var chosen: null
    /// What the finder found for it
    property var found: []
    property string formError: ""
    readonly property bool ready: page.kind < 2 ? page.chosen !== null
        : nameField.text.trim() !== "" && commandLine.text.trim() !== ""

    readonly property var shown: page.rows.filter(h => page.filter === ""
        || (h.title + " " + h.target + " " + h.keys + " " + h.group).toLowerCase().indexOf(page.filter) >= 0)

    // Nothing scrolls: one group of the cheat sheet at a time, in two columns, or what the filter
    // finds, as many as there is room for
    readonly property var groupNames: {
        const names = []
        for (const h of page.rows) if (names.indexOf(h.group) < 0) names.push(h.group)
        return names
    }
    property string group: ""
    readonly property string groupShown: page.groupNames.indexOf(page.group) >= 0 ? page.group : (page.groupNames[0] || "")
    /// The height there is for the list: Settings tells it
    property real room: 520
    readonly property int perColumn: Math.max(4, Math.floor(page.room / (Theme.control + Theme.space2)))
    readonly property var listed: page.filter !== "" ? page.shown : page.rows.filter(h => h.group === page.groupShown)
    readonly property var columnsOf: [page.listed.slice(0, page.perColumn), page.listed.slice(page.perColumn, 2 * page.perColumn)]

    spacing: Theme.space3

    function refresh() {
        search.call("hotkeys", {}, r => {
            const all = (r || []).filter(h => !h.scope && !h.submap)
            // Your own first, right under the form they come from
            page.rows = all.filter(h => h.added).concat(all.filter(h => !h.added))
        })
    }
    onActiveChanged: {
        if (active) {
            refresh()
            if (row === "add") openForm()
        } else {
            page.adding = false
            page.recording = ""
        }
    }
    onRowChanged: if (active && row === "add") openForm()

    function done(own) {
        page.recording = ""
        page.error = ""
        Quickshell.execDetached(["hyprctl", "reload"])
        page.refresh()
    }

    function setKeys(id, keys) {
        search.call("set_key", { id: id, keys: keys }, page.done)
    }

    /// The keys of a key press, as the cheat sheet writes them: what Hyprland matches, the key as
    /// it is without Shift. "" for a lone modifier, null for a key it cannot be told by
    function keysOf(event) {
        const named = {
            [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return", [Qt.Key_Space]: "Space", [Qt.Key_Tab]: "Tab",
            [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down",
            [Qt.Key_Print]: "Print", [Qt.Key_Equal]: "=", [Qt.Key_Minus]: "-",
            // The signs and letters a keyboard has keys of their own for, and the keys over the arrows
            [Qt.Key_Period]: ".", [Qt.Key_Comma]: ",", [Qt.Key_Slash]: "/", [Qt.Key_Semicolon]: ";", [Qt.Key_Apostrophe]: "'",
            [Qt.Key_BracketLeft]: "[", [Qt.Key_BracketRight]: "]", [Qt.Key_Backslash]: "\\", [Qt.Key_QuoteLeft]: "`",
            [Qt.Key_Less]: "<", [Qt.Key_Dollar]: "$", [Qt.Key_section]: "§",
            [Qt.Key_Adiaeresis]: "Ä", [Qt.Key_Odiaeresis]: "Ö", [Qt.Key_Udiaeresis]: "Ü",
            [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert", [Qt.Key_Home]: "Home", [Qt.Key_End]: "End",
            [Qt.Key_PageUp]: "PageUp", [Qt.Key_PageDown]: "PageDown"
        }
        // The number block by the place of each key (its keycode): Num Lock changes what it types
        const pad = {
            106: "Num/", 63: "Num*", 82: "Num-", 86: "Num+", 91: "Num.", 104: "NumEnter",
            90: "Num0", 87: "Num1", 88: "Num2", 89: "Num3", 83: "Num4", 84: "Num5", 85: "Num6",
            79: "Num7", 80: "Num8", 81: "Num9"
        }
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        let key = ""
        if (event.modifiers & Qt.KeypadModifier) {
            key = pad[event.nativeScanCode] || ""
        } else if (shift && event.nativeScanCode >= 10 && event.nativeScanCode <= 19) {
            // With Shift the row of digits types signs (/ is Shift 7 on a Swiss keyboard), but
            // Hyprland goes by the digit
            key = String((event.nativeScanCode - 9) % 10)
        } else {
            key = named[event.key] || ""
            // A sign typed with Shift sits on another key, which this cannot tell
            if (shift && key !== "" && key.length === 1 && "§$<-=.,/;'[]\\`".indexOf(key) >= 0) return null
        }
        if (!key && event.key >= Qt.Key_A && event.key <= Qt.Key_Z) key = String.fromCharCode(event.key)
        if (!key && event.key >= Qt.Key_0 && event.key <= Qt.Key_9) key = String.fromCharCode(event.key)
        if (!key && event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12) key = "F" + (event.key - Qt.Key_F1 + 1)
        if (!key) {
            const modifiers = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Meta, Qt.Key_Alt, Qt.Key_AltGr,
                Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock]
            return modifiers.indexOf(event.key) >= 0 ? "" : null
        }
        const mods = []
        if (event.modifiers & Qt.MetaModifier) mods.push("Super")
        if (event.modifiers & Qt.ShiftModifier) mods.push("Shift")
        if (event.modifiers & Qt.ControlModifier) mods.push("Ctrl")
        if (event.modifiers & Qt.AltModifier) mods.push("Alt")
        return mods.concat([key]).join(" ")
    }

    function openForm() {
        page.recording = ""
        page.error = ""
        page.formError = ""
        page.chosen = null
        page.found = []
        kinds.currentIndex = 0
        nameField.text = ""
        finder.text = ""
        commandLine.text = ""
        inTerminal.checked = false
        page.adding = true
        for (const part of [kindsIn, whatIn, belowIn, actionsIn]) part.play()
        finder.field.forceActiveFocus()
    }

    /// Another kind: what was found or chosen for the last one goes
    function switchKind(index) {
        kinds.currentIndex = index
        page.chosen = null
        page.found = []
        page.formError = ""
        finder.text = ""
        if (index < 2) finder.field.forceActiveFocus()
        else commandLine.field.forceActiveFocus()
    }

    function find() {
        // Typing again lets go of what was chosen
        if (page.chosen && page.chosen.title !== finder.text) page.chosen = null
        if (finder.text.trim() === "") {
            page.found = []
            return
        }
        search.call("query", { text: finder.text, filter: page.kind === 0 ? "app" : "action", limit: 5 },
            r => page.found = (r && r.results) || [])
    }

    /// Takes an app or an action; the finder then holds its name
    function choose(entry) {
        page.chosen = entry
        finder.text = entry.title
    }

    /// Adds the new hotkey without keys and records them on its row
    function next() {
        if (!page.ready) return
        page.formError = ""
        const key = { title: nameField.text.trim() || (page.chosen ? page.chosen.title : "") }
        if (page.kind < 2) {
            key.entry = page.chosen.id
        } else {
            key.run = commandLine.text.trim()
            key.terminal = inTerminal.checked
        }
        search.call("add_key", key, added => {
            page.adding = false
            filterField.text = ""
            page.marked = added.id
            markTime.restart()
            page.recording = added.id
            catcher.forceActiveFocus()
            page.refresh()
        })
    }

    Timer { id: markTime; interval: 1600; onTriggered: page.marked = "" }

    Backend {
        id: search
        service: "search"
        onFailed: (method, message) => {
            if (method === "add_key") page.formError = message
            else page.error = message
        }
    }

    // The groups, the filter and the way to a hotkey of your own
    Item {
        width: parent.width
        // The groups take the line under the filter, so they stay on one line
        height: tools.height + Theme.space2 + groupRow.height
        Flow {
            id: groupRow
            y: tools.height + Theme.space2
            width: parent.width
            spacing: Theme.space1
            opacity: page.filter === "" ? 1 : 0.4
            Repeater {
                model: page.groupNames
                Button {
                    required property string modelData
                    text: modelData
                    variant: modelData === page.groupShown ? "primary" : "quiet"
                    onClicked: { page.group = modelData; filterField.text = "" }
                }
            }
        }
        // The filter on the left, the way to a hotkey of your own on the right
        Item {
            id: tools
            width: parent.width
            height: Math.max(filterField.height, addButton.height)
            SearchField {
                id: filterField
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(320, parent.width - addButton.width - Theme.space3)
                placeholderText: "Filter"
                onTextChanged: page.filter = text.toLowerCase()
            }
            Button {
                id: addButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconName: "plus"
                text: "Add hotkey"
                // The form has the main action while it is open
                variant: page.adding ? "default" : "primary"
                enabled: !page.adding
                onClicked: page.openForm()
            }
        }
    }

    // A new hotkey: what it does and its name. It opens downwards, its parts arrive one by one
    Item {
        width: parent.width
        height: page.adding ? form.implicitHeight : 0
        visible: height > 0
        clip: true
        Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        Column {
            id: form
            width: parent.width
            spacing: Theme.space2
            topPadding: Theme.space1
            bottomPadding: Theme.space3
            Keys.onEscapePressed: page.adding = false

            Segmented {
                id: kinds
                model: ["App", "Action", "Command"]
                onActivated: index => page.switchKind(index)
                Entrance { id: kindsIn; auto: false }
            }

            Row {
                id: what
                width: parent.width
                spacing: Theme.space2
                TextField {
                    id: nameField
                    width: (parent.width - parent.spacing) / 3
                    placeholderText: page.chosen ? page.chosen.title : "Name"
                    onAccepted: page.next()
                }
                SearchField {
                    id: finder
                    visible: page.kind < 2
                    width: parent.width - nameField.width - parent.spacing
                    placeholderText: page.kind === 0 ? "Find an app" : "Find an action"
                    onTextChanged: page.find()
                    onAccepted: if (page.found.length > 0) page.choose(page.found[0])
                }
                TextField {
                    id: commandLine
                    visible: page.kind === 2
                    width: parent.width - nameField.width - parent.spacing
                    placeholderText: "Command line"
                    onAccepted: page.next()
                }
            }
            Entrance { id: whatIn; target: what; auto: false; delay: Theme.stagger }

            Column {
                id: below
                width: parent.width
                Entrance { id: belowIn; auto: false; delay: 2 * Theme.stagger }

                Repeater {
                    model: page.kind < 2 ? page.found : []
                    ListRow {
                        required property var modelData
                        width: below.width
                        text: modelData.title
                        iconName: Icons.path(modelData.icon || "") ? modelData.icon : modelData.kind === "app" ? "app-window" : ""
                        // Where an action lives; every app lives under Apps
                        detail: page.kind === 1 ? (modelData.path || []).join(" › ") : ""
                        selected: page.chosen !== null && page.chosen.id === modelData.id
                        onClicked: page.choose(modelData)
                    }
                }
                Label {
                    visible: page.kind < 2 && finder.text.trim() !== "" && page.found.length === 0
                    textStyle: "caption"
                    color: Theme.textFaint
                    text: page.kind === 0 ? "No app by that name." : "No action by that name."
                }
                CheckBox {
                    id: inTerminal
                    visible: page.kind === 2
                    text: "In the terminal"
                }
            }

            Label {
                visible: page.formError !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                textStyle: "caption"
                color: Theme.error
                text: page.formError
            }

            Row {
                id: actions
                spacing: Theme.space2
                Entrance { id: actionsIn; auto: false; delay: 3 * Theme.stagger }
                Button { variant: "quiet"; text: "Cancel"; onClicked: page.adding = false }
                Button { variant: "primary"; text: "Next: the keys"; enabled: page.ready; onClicked: page.next() }
            }
        }
    }

    Label {
        visible: page.error !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.error
        text: page.error
    }

    // Takes the key presses while a binding waits for new keys
    Item {
        id: catcher
        width: 1
        height: 1
        focus: page.recording !== ""
        Keys.onPressed: event => {
            event.accepted = true
            if (event.key === Qt.Key_Escape) { page.recording = ""; return }
            if (event.key === Qt.Key_Backspace) { page.setKeys(page.recording, ""); return }
            const keys = page.keysOf(event)
            if (keys === null) page.error = "This key cannot be told apart for Hyprland: take another one, or this one without Shift"
            else if (keys !== "") page.setKeys(page.recording, keys)
        }
    }

    // The keys, in two columns side by side
    Row {
        width: parent.width
        spacing: Theme.space3
        Repeater {
            model: 2
            SettingGroup {
                id: column
                required property int index
                width: (parent.width - parent.spacing) / 2
                visible: page.columnsOf[index].length > 0 || index === 0
                // The second column has a head too, empty, so its rows stand level with the first
                title: index === 0 ? (page.filter !== "" ? "Found" : page.groupShown) : "\u00a0"
                summary: index === 0 ? (page.listed.length === 1 ? "1 key" : page.listed.length + " keys") : ""
                Repeater {
                    model: page.columnsOf[column.index]
                    Column {
                        id: entry
                        required property var modelData
                        width: parent.width

                        // A new one of your own arrives in its place
                        Entrance { id: arrive; target: row; auto: false }
                        Component.onCompleted: if (page.marked === entry.modelData.id) arrive.play()

                        HotkeyRow {
                            id: row
                            width: parent.width
                            action: entry.modelData.title
                            // The group says it already: "Learn" under Learn; what the filter finds names its group
                            target: page.filter !== "" ? entry.modelData.group
                                : entry.modelData.group.toLowerCase().startsWith((entry.modelData.target || "").toLowerCase())
                                ? "" : entry.modelData.target
                            keys: page.recording === entry.modelData.id ? "" : (entry.modelData.keys || "off")
                            recording: page.recording === entry.modelData.id
                            marked: page.marked === entry.modelData.id
                            tail: entry.modelData.added ? "remove" : entry.modelData.changed ? "reset" : ""
                            onRecord: {
                                page.error = ""
                                page.adding = false
                                page.recording = entry.modelData.id
                                catcher.forceActiveFocus()
                            }
                            onReset: search.call("reset_key", { id: entry.modelData.id }, page.done)
                            onRemove: search.call("remove_key", { id: entry.modelData.id }, page.done)

                            // Moving and resizing with the mouse take a mouse button: held modifiers and a click
                            MouseArea {
                                anchors.fill: parent
                                enabled: page.recording === entry.modelData.id && (entry.modelData.keys || "").indexOf("Drag") >= 0
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onPressed: mouse => {
                                    const mods = []
                                    if (mouse.modifiers & Qt.MetaModifier) mods.push("Super")
                                    if (mouse.modifiers & Qt.ShiftModifier) mods.push("Shift")
                                    if (mouse.modifiers & Qt.ControlModifier) mods.push("Ctrl")
                                    if (mouse.modifiers & Qt.AltModifier) mods.push("Alt")
                                    // Without a modifier every click would move windows
                                    if (mods.length === 0) { page.error = "Hold a modifier while clicking"; return }
                                    page.setKeys(entry.modelData.id, mods.concat([mouse.button === Qt.RightButton ? "RightDrag" : "Drag"]).join(" "))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Label {
        visible: page.listed.length > 2 * page.perColumn
        textStyle: "caption"
        color: Theme.textMuted
        text: (page.listed.length - 2 * page.perColumn) + " more. The filter narrows them down."
    }

    Label {
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.textFaint
        text: "Click a key and press the new one; Esc stops, Backspace takes the key away. A key of the mouse takes a click with the modifiers held. Keys that Hyprland already uses never reach this window: those are taken."
    }
}
