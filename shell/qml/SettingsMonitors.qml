// The screens of the desktop for Settings › Display: what Hyprland shows, what was chosen here, and
// writing it. The choices go to ~/.config/strix/monitors.lua (one hl.monitor per screen, read by the
// Hyprland configuration of Strix) and Hyprland reloads; monitors.json beside it keeps them for the
// page, which is also how a screen that is off stays in the list.
// A change that may leave a screen black is on trial: unless it is kept within some seconds, what
// was before comes back.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Item {
    id: root

    readonly property string dir: Quickshell.env("HOME") + "/.config/strix"
    /// Screen name to what was chosen: scale, size ("1920x1080"), rate, place, mirror, vrr, off
    property var chosen: ({})
    function own(name) { return root.chosen[name] || ({}) }

    /// The screens Hyprland shows, then the ones that are off here. x, y, wide and high in the
    /// pixels windows are laid out in
    readonly property var screens: {
        const on = Hyprland.monitors.values.map(m => {
            const more = m.lastIpcObject || {}
            const turned = (more.transform || 0) % 2 === 1
            return {
                name: m.name, title: m.description || "", off: false,
                width: m.width, height: m.height, scale: m.scale || 1, rate: more.refreshRate || 0,
                x: m.x, y: m.y,
                wide: (turned ? m.height : m.width) / (m.scale || 1), high: (turned ? m.width : m.height) / (m.scale || 1),
                modes: more.availableModes || []
            }
        })
        const off = Object.keys(root.chosen).filter(name => root.own(name).off && !on.some(m => m.name === name))
            .map(name => ({ name: name, title: "", off: true, width: 0, height: 0, scale: 1, rate: 0, x: 0, y: 0, wide: 1920, high: 1080, modes: [] }))
        return on.concat(off)
    }
    readonly property var lit: root.screens.filter(s => !s.off)
    /// Its maker and model, without the serial number
    function words(screen) {
        return (screen.title || "").replace(/\s+#?[A-Z0-9]{8,}$/i, "").replace(/^(.+?) (Inc\.|Corporation|Co\.,? Ltd\.?) /, "").trim()
    }
    /// The name a person knows it by
    function called(screen) {
        const words = root.words(screen)
        // Two of the same kind are told apart by where they are plugged in
        const same = root.screens.some(s => s.name !== screen.name && s.title !== "" && root.words(s) === words)
        return words === "" ? screen.name : same ? words + " (" + screen.name + ")" : words
    }

    /// "1920x1080@60.00Hz" as its parts
    function mode(text) {
        const m = /^(\d+x\d+)@([\d.]+)Hz$/.exec(text)
        return m ? { size: m[1], rate: Number(m[2]) } : null
    }
    /// The sizes a screen offers, the largest first
    function sizes(screen) {
        const all = []
        for (const text of screen.modes) {
            const m = root.mode(text)
            if (m && all.indexOf(m.size) < 0) all.push(m.size)
        }
        const area = s => s.split("x").reduce((a, b) => a * b, 1)
        return all.sort((a, b) => area(b) - area(a))
    }
    /// The rates a screen offers at a size, the highest first
    function rates(screen, size) {
        const all = []
        for (const text of screen.modes) {
            const m = root.mode(text)
            if (m && m.size === size && !all.some(r => Math.round(r) === Math.round(m.rate))) all.push(m.rate)
        }
        return all.sort((a, b) => b - a)
    }
    function sizeOf(screen) { return root.own(screen.name).size || screen.width + "x" + screen.height }

    // ------------------------------------------------ changing
    /// What was there before the change on trial, null while there is none
    property var before: null
    /// The scales from then, for the screens that never had one chosen: until Hyprland is asked
    /// again it still tells the one on trial
    property var scales: ({})
    property int seconds: 0
    readonly property bool trying: root.before !== null
    Timer {
        interval: 1000
        repeat: true
        running: root.trying
        onTriggered: { root.seconds -= 1; if (root.seconds <= 0) root.takeBack() }
    }
    function keep() { root.before = null }
    function takeBack() {
        const old = root.before
        root.before = null
        if (old) root.write(old)
    }

    /// Changes what is chosen for a screen ({ scale: 1.5 }); on trial where it may go dark
    function set(name, change, risky) {
        if (risky && !root.trying) {
            root.before = root.chosen
            const now = {}
            for (const s of root.lit) now[s.name] = s.scale
            root.scales = now
        }
        if (risky) root.seconds = 15
        const next = JSON.parse(JSON.stringify(root.chosen))
        next[name] = Object.assign(next[name] || {}, change)
        root.write(next)
    }

    function write(next) {
        root.chosen = next
        // One protected call for each screen: a mistake in one leaves the others as they are
        const lines = ["-- Written by Settings › Display; change it there."]
        for (const output in next) {
            const c = next[output]
            if (c.off) {
                lines.push("pcall(hl.monitor, { output = " + JSON.stringify(output) + ", disabled = true })")
                continue
            }
            const parts = [
                "output = " + JSON.stringify(output),
                "mode = " + JSON.stringify(c.size ? c.size + (c.rate ? "@" + c.rate : "") : "highres"),
                "position = " + JSON.stringify(c.place || "auto"),
                // Not chosen: the scale it has now, which may be the one Strix gives a laptop
                "scale = " + (c.scale || root.scales[output] || (root.lit.find(m => m.name === output) || {}).scale || JSON.stringify("auto"))
            ]
            if (c.mirror) parts.push("mirror = " + JSON.stringify(c.mirror))
            if (c.vrr !== undefined) parts.push("vrr = " + c.vrr)
            lines.push("pcall(hl.monitor, { " + parts.join(", ") + " })")
        }
        Quickshell.execDetached(["mkdir", "-p", root.dir])
        stored.setText(JSON.stringify(next, null, 2) + "\n")
        lua.setText(lines.join("\n") + "\n")
        apply.restart()
    }

    visible: false
    Component.onCompleted: Hyprland.refreshMonitors()

    FileView {
        id: stored
        path: root.dir + "/monitors.json"
        printErrors: false
        // An undo in History writes it too
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const read = JSON.parse(text())
                // Until 0.6 the file held only the scale of each screen
                for (const name in read) if (typeof read[name] === "number") read[name] = { scale: read[name] }
                root.chosen = read
            } catch (e) {
                root.chosen = {}
            }
            again.restart()
        }
        // Undone in History down to nothing chosen
        onLoadFailed: root.chosen = {}
    }
    FileView { id: lua; path: root.dir + "/monitors.lua"; printErrors: false }

    // After the files are written; then the list of screens and their modes is read again
    Timer {
        id: apply
        interval: 300
        onTriggered: {
            Quickshell.execDetached(["hyprctl", "reload"])
            again.restart()
        }
    }
    Timer { id: again; interval: 1200; onTriggered: { Hyprland.refreshMonitors(); if (!root.trying) root.scales = {} } }
}
