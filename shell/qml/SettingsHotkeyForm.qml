// A hotkey of your own, on Settings › Hotkeys: what it does (an app or an action of Search, or a
// command, in the terminal or not) and its name. Its keys are pressed after that, on its row.
import QtQuick
import Strix

SettingsGroup {
    id: root

    readonly property string row: "add"
    /// Come here from outside: the typing starts at once
    function flash() { finder.field.forceActiveFocus() }

    /// The search service (Backend)
    required property var search
    /// Why the last one was not taken
    property string error: ""
    /// { title, entry } or { title, run, terminal }, as the service takes it
    signal made(var key)
    signal cancelled()

    readonly property var kinds: ["App", "Action", "Command"]
    property int kind: 0
    property var chosen: null
    property var found: []
    readonly property bool ready: root.kind < 2 ? root.chosen !== null : line.text.trim() !== "" && name.text.trim() !== ""

    function start() {
        root.kind = 0
        root.error = ""
        inTerminal.checked = false
        for (const field of [name, line, finder]) field.text = ""
        root.chosen = null
        root.found = []
        finder.field.forceActiveFocus()
    }
    function find(text) {
        // Typing again lets go of what was chosen
        if (root.chosen && root.chosen.title !== text) root.chosen = null
        if (text === "" || root.chosen) { root.found = []; return }
        root.search.call("query", { text: text, filter: root.kind === 0 ? "app" : "action", limit: 5 }, r => {
            root.found = ((r && r.results) || []).map(e => ({
                text: e.title, value: e.id, entry: e,
                icon: Icons.path(e.icon || "") ? e.icon : e.kind === "app" ? "app-window" : "",
                // Where an action lives; every app lives under Apps
                detail: root.kind === 1 ? (e.path || []).join(" › ") : ""
            }))
        })
    }
    function make() {
        if (!root.ready) return
        const key = { title: name.text.trim() || (root.chosen ? root.chosen.title : "") }
        if (root.kind < 2) key.entry = root.chosen.id
        else { key.run = line.text.trim(); key.terminal = inTerminal.checked }
        root.made(key)
    }

    // Hidden it would keep the keyboard
    enabled: visible
    title: "New hotkey"
    Keys.onEscapePressed: root.cancelled()

    SettingsRow {
        title: "It opens"
        SettingsSegments {
            model: root.kinds
            currentIndex: root.kind
            onActivated: index => {
                root.kind = index
                root.chosen = null
                root.found = []
                finder.text = ""
                // The keyboard may be on its way to the next option
                const at = root.Window.activeFocusItem
                if (at && at.visualFocus) return
                if (index < 2) finder.field.forceActiveFocus()
                else line.field.forceActiveFocus()
            }
        }
    }
    SettingsRow {
        visible: root.kind < 2
        title: root.kinds[root.kind]
        text: root.chosen ? "Chosen" : ""
        SettingsFinder {
            id: finder
            width: 320
            placeholderText: root.kind === 0 ? "Find an app" : "Find an action"
            results: root.found
            none: root.chosen ? "" : root.kind === 0 ? "No app by that name." : "No action by that name."
            onTyped: text => root.find(text)
            onTaken: entry => { root.chosen = entry.entry; text = entry.text; root.found = [] }
            onPassed: root.make()
        }
    }
    SettingsRow {
        visible: root.kind === 2
        title: "Command"
        TextField { id: line; width: 320; placeholderText: "ghostty -e btop"; onAccepted: root.make() }
    }
    SettingsSwitch {
        id: inTerminal
        visible: root.kind === 2
        title: "Run it in the terminal"
        onToggled: on => checked = on
    }
    SettingsRow {
        title: "Name"
        text: root.kind < 2 ? "If you want another one than its own" : ""
        TextField { id: name; width: 320; placeholderText: root.chosen ? root.chosen.title : "Name"; onAccepted: root.make() }
    }
    SettingsRow {
        title: root.error !== "" ? "Not added" : ""
        text: root.error !== "" ? root.error : "Next, press the keys it should have."
        problem: root.error !== ""
        Button { text: "Cancel"; variant: "quiet"; onClicked: root.cancelled() }
        Button { text: "Next"; variant: "primary"; enabled: root.ready; onClicked: root.make() }
    }
}
