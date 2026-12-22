// The night light (strix-nightlight), one for all who show it: the dock, the battery panel and
// Settings. It also changes behind their back (the hours, a key), so whoever shows it asks anew.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool on: false
    /// In kelvin, from `coolest`, hardly to be seen, to `warmest`, a candle
    property int warmth: 4500
    readonly property int coolest: 6000
    readonly property int warmest: 2500
    /// The hours it is on by itself, as "20:00"
    property string from: "20:00"
    property string to: "07:00"
    /// They are in a hyprsunset.conf of one's own, and nothing here changes them
    property bool own: false

    function refresh() { root.run(["show"]) }
    function turn(on) {
        root.on = on
        root.run([on ? "on" : "off"])
    }
    /// Shows a warmth while it is chosen; `choose` keeps it
    function look(kelvin) {
        root.warmth = Math.max(root.warmest, Math.min(root.coolest, Math.round(kelvin / 100) * 100))
        root.run(["try", String(root.warmth)])
    }
    /// Keeps the warmth that is shown. A light that is off was only on to be looked at
    function choose() {
        root.run(["set", "warmth", String(root.warmth)])
        if (!root.on) root.run(["off"])
    }
    /// A step of the wheel, 1 for warmer; it is kept once the wheel rests
    function step(by) {
        root.look(root.warmth - 100 * by)
        rests.restart()
    }
    Timer { id: rests; interval: 600; onTriggered: root.choose() }
    function setFrom(hour) { root.from = hour; root.run(["set", "from", hour]) }
    function setTo(hour) { root.to = hour; root.run(["set", "to", hour]) }

    // One call after the other. Of several looks that wait only the last counts, and what is the
    // case is read once nothing waits any more
    property var waiting: []
    function run(words) {
        const last = root.waiting[root.waiting.length - 1]
        if (last && (last[0] === "show" || last[0] === "try" && words[0] === "try")) root.waiting.pop()
        root.waiting.push(words)
        if (!command.running) root.next()
    }
    function next() {
        if (root.waiting.length === 0) return
        command.command = ["strix-nightlight"].concat(root.waiting.shift())
        command.running = true
    }
    Process {
        id: command
        stdout: StdioCollector { id: said }
        onExited: (code, status) => {
            const words = command.command
            if (root.waiting.length > 0) Qt.callLater(root.next)
            else if (words[1] === "show") root.take(said.text)
            // While a warmth is only looked at, `on` stays what it was before
            else if (words[1] !== "try") Qt.callLater(root.refresh)
        }
    }
    function take(text) {
        try {
            const now = JSON.parse(text)
            root.on = now.on
            root.warmth = now.warmth
            root.from = now.from
            root.to = now.to
            root.own = now.own
        } catch (e) {
            console.warn("Strix night light: " + e)
        }
    }
}
