// The programs that take the most of the processor or hold the most memory. One top runs as long as
// somebody looks and tells every five seconds; it is not started again and again.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// { name, share of the whole processor from 0 to 1, memory in bytes }, not sorted
    property var all: []
    readonly property var busiest: all.filter(p => p.share >= 0.001).sort((a, b) => b.share - a.share).slice(0, 14)
    readonly property var largest: all.slice().sort((a, b) => b.memory - a.memory).slice(0, 14)

    onOnChanged: { if (!on) return; root.rows = []; root.looks = 0 }
    property var rows: []
    property int looks: 0
    property var fresh: null

    /// top cuts names at 15 letters, NixOS starts many programs through a wrapper named
    /// .name-wrapped, and a browser runs each page as a program of its own: the name as one knows it
    readonly property var known: ({ "Isolated Web Co": "Web pages", "Web Content": "Web pages", "WebExtensions": "Browser add-ons", "Privileged Cont": "Browser", "Utility Process": "Browser" })
    function plain(name) { return root.known[name] ? root.known[name] : name.startsWith(".") ? name.slice(1).replace(/-w(r(a(p(p(e(d)?)?)?)?)?)?$/, "") : name }
    function bytes(text) {
        const m = /^([\d.]+)([mgt]?)$/.exec(text)
        return m ? Number(m[1]) * ({ "": 1024, m: 1048576, g: 1073741824, t: 1099511627776 })[m[2]] : 0
    }
    /// One look of top is complete: the programs by name, all their processes together
    function take() {
        const sum = {}, cores = Math.max(1, Load.cores)
        for (const l of root.rows) {
            const f = l.trim().split(/\s+/)
            if (f.length < 12) continue
            const name = root.plain(f.slice(11).join(" "))
            const p = sum[name] || (sum[name] = { name: name, share: 0, memory: 0 })
            p.share += Number(f[8]) / 100 / cores
            // What it holds for itself: what programs share is counted once by nobody
            p.memory += Math.max(0, root.bytes(f[5]) - root.bytes(f[6]))
        }
        delete sum.top
        // What holds nothing is a part of the kernel
        root.fresh = Object.keys(sum).map(n => sum[n]).filter(p => p.memory > 0)
    }

    // The number of cores
    Use { of: Load; when: root.on }
    Connections {
        target: Pulse
        enabled: root.on
        function onShow() { if (root.fresh) { root.all = root.fresh; root.fresh = null } }
    }
    Process {
        running: root.on
        command: ["env", "LC_ALL=C", "top", "-b", "-d", "5", "-w", "512"]
        stdout: SplitParser {
            onRead: line => {
// Each look begins with the names of its columns; the line over them hangs on to the
                // last program of the look before
                if (/^\s*PID /.test(line)) { root.rows = []; root.looks += 1; return }
                if (/^\s*\d+ /.test(line)) root.rows.push(line)
                // The first look counts from the start of each program and says nothing about now
                done.restart()
            }
        }
    }
    // The lines of one look come at once: when they stop, it is complete
    Timer { id: done; interval: 40; onTriggered: if (root.looks > 1) root.take() }
}
