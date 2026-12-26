// What the widgets of all screens share (DeskWidgets): the layout in ~/.config/strix/widgets.json,
// whether they are being arranged, and the timer, which goes on while its widget is off the desktop.
// Each screen shows its part of the layout: the entries that name it in `screen`. The first screen
// also shows those without a screen and those of a screen that is not connected, so nothing is lost
// when a monitor is unplugged; they keep their screen and go back when it returns.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.widgets

Singleton {
    id: root

    // An entry of the layout:
    //   { "id": "system", "type": "system", "screen": "DP-1", "col": 0, "row": 0, "w": 4, "h": 2, "props": { "first": "memory" } }
    property bool arranging: false
    /// The screen whose board shows the shelf while the desktop is arranged: the one it was asked for on
    property string shelfOn: ""
    property var layout: []
    /// What the file held when it was last read or written: its own echo changes nothing
    property string written: ""

    /// The file as it was when it could not be read as a layout: set aside before anything is written
    property string spoiled: ""

    /// Entries as the grid needs them: each with an id of its own, also where one wrote them by hand,
    /// and none of a kind that is gone (Kinds): the others stay where they stood
    function named(list) {
        const taken = {}
        return list.filter(e => e && typeof e === "object" && e.type && (e.source || !Kinds.gone.includes(e.type))).map(e => {
            const wish = String(e.id || e.type)
            let id = wish
            for (let n = 2; taken[id]; n++) id = wish + "-" + n
            taken[id] = true
            return id === e.id ? e : Object.assign({}, e, { id: id })
        })
    }

    /// What the widgets of each screen cover, by its name: rectangles on the desktop. What the plate
    /// itself carries (DesktopClock) steps aside for them
    property var ground: ({})
    function covers(name, rects) { root.ground = Object.assign({}, root.ground, { [name]: rects }) }

    /// The names of the connected screens
    readonly property var screens: Quickshell.screens.map(s => s.name)

    /// Whether an entry stands on the screen `name`
    function shows(entry, name, first) {
        if (entry.screen === name) return true
        return first && (!entry.screen || root.screens.indexOf(entry.screen) < 0)
    }
    /// The part of the layout on the screen `name`, as its grid knows the entries: without their
    /// screen, so what the grid told comes back to it unchanged and it builds nothing anew. Its own
    /// come first: a guest from a screen that is away takes what room they leave
    function on(name, first) {
        const guest = e => !!e.screen && e.screen !== name
        const all = root.layout.filter(e => root.shows(e, name, first))
        return all.filter(e => !guest(e)).concat(all.filter(guest)).map(e => {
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
        if (root.spoiled !== "") aside.setText(root.spoiled)
        root.spoiled = ""
        root.written = JSON.stringify(root.layout, null, 2) + "\n"
        store.setText(root.written)
    }

    /// Starts or ends the arranging, from the screen `name`
    function arrange(name) {
        if (!root.arranging) root.shelfOn = name || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
        root.arranging = !root.arranging
    }

    // The timer. It has one countdown; who runs it (`timerFor`: nobody in particular, or the rounds
    // of Focus) names it
    signal timerOver(string who)
    property string timerFor: ""
    property string timerTitle: "Timer"
    /// What was set by hand, for the reset
    property int timerSet: 25 * 60
    property int timerTotal: 25 * 60
    property int timerLeft: timerTotal
    property bool timerRunning: false
    /// A running job for the lens of the desktop: its share from 0 to 1 (below 0: none), who, what
    readonly property real job: timerRunning || timerLeft < timerTotal ? 1 - timerLeft / timerTotal : -1
    readonly property string jobTitle: root.timerTitle
    readonly property string jobText: root.clock(timerLeft) + (timerRunning ? " left" : " left, paused")
    function clock(seconds) { return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0") }
    /// Sets the timer to `seconds` while it stands, a minute at least
    function setTimer(seconds) {
        if (root.timerRunning) return
        root.timerSet = Math.max(60, Math.round(seconds / 60) * 60)
        root.resetTimer()
    }
    /// Starts it for somebody, under a name of its own
    function startFor(who, title, seconds) {
        root.timerFor = who
        root.timerTitle = title
        root.timerTotal = seconds
        root.timerLeft = seconds
        root.timerRunning = true
    }
    function resetTimer() {
        root.timerRunning = false
        root.timerFor = ""
        root.timerTitle = "Timer"
        root.timerTotal = root.timerSet
        root.timerLeft = root.timerSet
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.timerRunning
        onTriggered: {
            root.timerLeft -= 1
            if (root.timerLeft > 0) return
            const who = root.timerFor, passed = root.timerTotal
            root.resetTimer()
            root.timerOver(who)
            if (who === "") Quickshell.execDetached(["notify-send", "--app-name=Timer", "The timer is over", root.clock(passed) + " have passed"])
        }
    }

    IpcHandler {
        target: "widgets"
        function arrange(): void { root.arrange("") }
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
        onLoadFailed: root.layout = root.usual
        onLoaded: {
            if (text() === root.written) return
            let read = null
            try { read = JSON.parse(text()) } catch (e) {}
            // A slip of the hand, or an editor that is half done: what stands stays
            if (!Array.isArray(read)) {
                root.spoiled = text()
                if (root.layout.length === 0) root.layout = root.usual
                return
            }
            root.spoiled = ""
            root.written = text()
            root.layout = root.named(read)
        }
    }
    /// The layout of a desktop nobody has arranged yet
    readonly property var usual: [{ id: "system", type: "system", col: 0, row: 0, w: 4, h: 2 }, { id: "playing", type: "playing", col: 0, row: 2, w: 4, h: 2 }]
    FileView { id: aside; path: store.path + ".broken"; preload: false; printErrors: false }
    Timer {
        interval: 3000
        running: root.spoiled !== ""
        onTriggered: Quickshell.execDetached(["notify-send", "--app-name=Widgets", "The layout of the widgets cannot be read", "widgets.json has a mistake in it. The desktop stays as it is; before the next change is kept, the file is set aside as widgets.json.broken."])
    }
}
