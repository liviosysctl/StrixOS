// Settings › Hotkeys: every key of Strix in the groups of the cheat sheet, looked through by typing,
// and changed one by one: press a row, then the new keys (Escape stops, Backspace takes them away).
// A key of the mouse (Drag, RightDrag) takes a click with the modifiers held, on its row. "Add
// hotkey" makes one of your own (SettingsHotkeyForm); your own stand first.
// The search service keeps changed keys in ~/.config/strix/keys.json and added ones in
// added-keys.json, and writes keys.lua and added-keys.lua for Hyprland, which reloads. A key that is
// taken is refused with what has it.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Strix
import Strix.Shell
import "SettingsKeystroke.js" as Keystroke

SettingsPage {
    id: page

    /// null until the search service told them
    property var told: null
    readonly property var rows: page.told || []
    property string filter: ""
    /// The hotkey that waits for its new keys, and why the last try was refused
    property string recording: ""
    property string error: ""
    property bool adding: false
    /// The row the keyboard goes back to once its keys are pressed; none after a click
    property string back: ""
    signal returned(string id)
    // What it was asked for may be the form (strix-settings hotkeys add), as often as it is asked
    function look() { if (page.active && page.settings && page.settings.row === "add") page.add() }
    Connections { target: page.settings; function onAskedChanged() { page.look() } }

    readonly property var shown: page.rows.filter(h => (h.title + " " + h.target + " " + h.keys + " " + h.group).toLowerCase().indexOf(page.filter) >= 0)
    readonly property var groups: {
        const names = []
        for (const h of page.rows) if (names.indexOf(h.group) < 0) names.push(h.group)
        return names
    }

    status: page.rows.length > 0 ? page.rows.length + " keys. Press one to change it." : ""
    aside: Button { iconName: "plus"; text: "Add hotkey"; enabled: !page.adding; onClicked: page.add() }

    function refresh() {
        search.call("hotkeys", {}, r => {
            const all = (r || []).filter(h => !h.scope)
            page.told = all.filter(h => h.added).concat(all.filter(h => !h.added))
        })
    }
    onActiveChanged: {
        if (active) { refresh(); look() }
        else { page.adding = false; page.back = ""; stop() }
    }
    // The service may not run: said only after it had its time
    Timer { interval: 2000; running: page.active && page.told === null; onTriggered: page.told = [] }

    function add() {
        page.recording = ""
        page.error = ""
        page.adding = true
        form.start()
    }
    function record(id, back) {
        page.error = ""
        page.adding = false
        page.back = back ? id : ""
        page.recording = id
        catcher.forceActiveFocus()
    }
    /// No longer waits for keys; the keyboard goes back to the row it came from, or to the window
    function stop() {
        // First the keyboard: taken from an item that is turned off, it lands anywhere on the page
        if (page.recording !== "") {
            if (page.back !== "") page.returned(page.back)
            else page.release()
        }
        page.recording = ""
        page.error = ""
    }
    function done() {
        page.stop()
        Quickshell.execDetached(["hyprctl", "reload"])
        page.refresh()
    }
    function setKeys(keys) { search.call("set_key", { id: page.recording, keys: keys }, page.done) }

    Backend {
        id: search
        service: "search"
        onFailed: (method, message) => {
            if (method === "add_key") form.error = message
            else if (method !== "hotkeys") page.error = message
        }
        onConnectedChanged: if (connected && page.active) page.refresh()
    }

    // Keys that do something already arrive here too, instead of doing it
    ShortcutInhibitor { window: page.QsWindow.window; enabled: page.recording !== "" }

    // Takes the key presses while a hotkey waits for new keys
    Item {
        id: catcher
        width: 1
        height: 0
        enabled: page.recording !== ""
        onActiveFocusChanged: if (!activeFocus && page.recording !== "") { page.recording = ""; page.error = "" }
        Keys.onPressed: event => {
            event.accepted = true
            if (event.key === Qt.Key_Escape) { page.stop(); return }
            if (event.key === Qt.Key_Backspace) { page.setKeys(""); return }
            const keys = Keystroke.read(event)
            if (keys === null) page.error = "Hyprland cannot tell this key from others. Take another one, or this one without Shift."
            else if (keys !== "") page.setKeys(keys)
        }
    }

    SettingsHotkeyForm {
        id: form
        visible: page.adding
        width: parent.width
        search: search
        onCancelled: { page.release(); page.adding = false }
        onMade: key => search.call("add_key", key, added => {
            page.adding = false
            finder.text = ""
            page.refresh()
            page.record(added.id, true)
        })
    }

    Item {
        readonly property string row: "all"
        function flash() {}
        width: parent.width
        height: finder.height
        SearchField {
            id: finder
            width: 280
            soft: true
            placeholderText: "Find a key or what it does"
            onTextChanged: page.filter = text.trim().toLowerCase()
            Keys.onEscapePressed: event => { event.accepted = text !== ""; text = "" }
        }
    }

    // Why its own keys could not come back, or why it could not be removed
    SettingsGroup {
        visible: page.error !== "" && page.recording === ""
        SettingsRow { iconName: "circle-alert"; title: "Not changed"; text: page.error; problem: true }
    }

    component Hotkeys: SettingsGroup {
        id: group
        property var entries: []
        Repeater {
            model: group.entries
            SettingsHotkey {
                id: hotkey
                required property var modelData
                entry: modelData
                grouped: page.filter !== ""
                recording: page.recording === modelData.id
                text: recording && page.error !== "" ? page.error : recording ? "Escape stops, Backspace takes the keys away" : described
                problem: recording && page.error !== ""
                onPressed: page.record(modelData.id, hotkey.reached)
                // Changed, the list is made anew: its row takes the keyboard back
                Component.onCompleted: if (page.back === modelData.id && page.recording === "" && page.active) take()
                Connections { target: page; function onReturned(id) { if (id === hotkey.modelData.id) hotkey.take() } }
                onReset: { page.error = ""; page.back = hotkey.reached ? modelData.id : ""; search.call("reset_key", { id: modelData.id }, page.done) }
                onRemove: { page.error = ""; page.back = ""; search.call("remove_key", { id: modelData.id }, page.done) }

                // Moving and sizing with the mouse take a mouse button: held modifiers and a click
                MouseArea {
                    parent: hotkey
                    anchors.fill: parent
                    enabled: hotkey.recording && (hotkey.modelData.keys || "").indexOf("Drag") >= 0
                    visible: enabled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: mouse => {
                        const mods = Keystroke.modifiers(mouse)
                        // Without a modifier every click would move windows
                        if (mods.length === 0) { page.error = "Hold a modifier while you click."; return }
                        page.setKeys(mods.concat([mouse.button === Qt.RightButton ? "RightDrag" : "Drag"]).join(" "))
                    }
                }
            }
        }
    }

    Hotkeys {
        visible: page.filter !== "" && page.shown.length > 0
        title: page.shown.length + " found"
        entries: page.filter !== "" ? page.shown : []
    }
    SettingsWait { visible: page.told === null; width: parent.width; text: "Reading the keys"; rows: 6 }
    SettingsGroup {
        visible: page.told !== null && page.shown.length === 0
        SettingsEmpty {
            title: page.rows.length === 0 ? "The keys could not be read" : "Nothing found"
            text: page.rows.length === 0 ? "The search service holds them. It starts with the session: log out and in again." : "Try another word, or a key such as “Super K”."
        }
    }
    Repeater {
        model: page.filter === "" ? page.groups : []
        Hotkeys {
            required property string modelData
            title: modelData
            entries: page.rows.filter(h => h.group === modelData)
        }
    }
}
