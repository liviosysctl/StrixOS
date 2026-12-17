// What the widgets of all screens share (DeskWidgets): the layout in ~/.config/strix/widgets.json,
// whether they are being arranged, and the timer, which goes on while its widget is off the desktop.
// Each screen shows its part of the layout: the entries that name it in `screen`. The first screen
// also shows those without a screen and those of a screen that is not connected, so nothing is lost
// when a monitor is unplugged; they keep their screen and go back when it returns.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool arranging: false
    property var layout: []
    /// What the file held when it was last read or written: its own echo changes nothing
    property string written: ""

    /// The names of the connected screens
    readonly property var screens: Quickshell.screens.map(s => s.name)

    /// Whether an entry stands on the screen `name`
    function shows(entry, name, first) {
        if (entry.screen === name) return true
        return first && (!entry.screen || root.screens.indexOf(entry.screen) < 0)
    }
    /// The part of the layout on the screen `name`, as its grid knows the entries: without their
    /// screen, so what the grid told comes back to it unchanged and it builds nothing anew
    function on(name, first) {
        return root.layout.filter(e => root.shows(e, name, first)).map(e => {
            const plain = Object.assign({}, e)
            delete plain.screen
            return plain
        })
    }
    /// Takes what a screen's grid tells: its part of the layout, the rest stays
    function keep(name, first, part) {
        const before = {}
        for (const e of root.layout) if (root.shows(e, name, first)) before[e.id] = e.screen || ""
        const rest = root.layout.filter(e => !root.shows(e, name, first))
        const taken = {}
        for (const e of rest) taken[e.id] = true
        const mine = part.map(e => {
            // A guest from a screen that is away keeps its screen; a new widget belongs to this one
            if (e.id in before) return before[e.id] ? Object.assign({}, e, { screen: before[e.id] }) : e
            // The grid names a new widget after its type, as the grid of another screen may have:
            // one name in the whole file, so the two never meet on one grid as the same widget
            let id = e.id
            for (let n = 2; taken[id]; n++) id = e.id + "-" + name + (n > 2 ? "-" + n : "")
            taken[id] = true
            return Object.assign({}, e, { id: id, screen: name })
        })
        root.layout = rest.concat(mine)
        root.written = JSON.stringify(root.layout, null, 2) + "\n"
        store.setText(root.written)
    }

    // The timer
    property int timerTotal: 25 * 60
    property int timerLeft: timerTotal
    property bool timerRunning: false
    /// A running job for the lens of the desktop: its share from 0 to 1 (below 0: none), who, what
    readonly property real job: timerRunning || timerLeft < timerTotal ? 1 - timerLeft / timerTotal : -1
    readonly property string jobTitle: "Timer"
    readonly property string jobText: root.clock(timerLeft) + (timerRunning ? " left" : " left, paused")
    function clock(seconds) { return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0") }
    /// Sets the timer to `seconds` while it stands, a minute at least
    function setTimer(seconds) {
        if (root.timerRunning) return
        root.timerTotal = Math.max(60, Math.round(seconds / 60) * 60)
        root.timerLeft = root.timerTotal
    }
    function resetTimer() { root.timerRunning = false; root.timerLeft = root.timerTotal }
    Timer {
        interval: 1000
        repeat: true
        running: root.timerRunning
        onTriggered: {
            root.timerLeft -= 1
            if (root.timerLeft > 0) return
            root.timerRunning = false
            root.timerLeft = root.timerTotal
            Quickshell.execDetached(["notify-send", "--app-name=Timer", "The timer is over", root.clock(root.timerTotal) + " have passed"])
        }
    }

    IpcHandler {
        target: "widgets"
        function arrange(): void { root.arranging = !root.arranging }
        function isArranging(): bool { return root.arranging }
        function count(): int { return root.layout.length }
        /// start, pause or reset the timer
        function timer(what: string): void {
            if (what === "start") root.timerRunning = true
            else if (what === "pause") root.timerRunning = false
            else if (what === "reset") root.resetTimer()
        }
    }

    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/widgets.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: root.layout = [{ id: "system", type: "system", col: 0, row: 0, w: 4, h: 2 }, { id: "playing", type: "playing", col: 0, row: 2, w: 4, h: 2 }]
        onLoaded: {
            if (text() === root.written) return
            root.written = text()
            let read = []
            try { read = JSON.parse(text()) } catch (e) {}
            root.layout = Array.isArray(read) ? read : []
        }
    }
}
