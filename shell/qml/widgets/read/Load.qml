// How busy the processor is and how full the memory, from /proc: shares from 0 to 1 and their last
// three minutes.
pragma Singleton
import QtQuick
import Quickshell.Io

Reader {
    id: root

    property real load: 0
    property real memory: 0
    property real memoryUsed: 0
    property real memoryTotal: 0
    property int cores: 1
    property var loads: []
    property var memories: []
    /// There is something to show
    readonly property bool ready: loads.length > 0

    readonly property int keep: 90
    property var last: null

    onOnChanged: if (on) { root.last = null; Pulse.hurry() }
    Use { of: Pulse; when: root.on }
    Connections {
        target: Pulse
        enabled: root.on
        function onRead() { stat.reload(); meminfo.reload() }
        function onShow() { root.take() }
    }
    FileView { id: stat; path: "/proc/stat"; printErrors: false }
    FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }

    function take() {
        const lines = stat.text().split("\n")
        const cpu = (lines[0] || "").trim().split(/\s+/).slice(1).map(Number)
        if (cpu.length >= 5) {
            root.cores = Math.max(1, lines.filter(l => /^cpu\d/.test(l)).length)
            // guest and guest_nice are in user and nice already
            const idle = cpu[3] + cpu[4], total = cpu.slice(0, 8).reduce((a, b) => a + b, 0)
            if (root.last && total > root.last.total) {
                root.load = Math.max(0, Math.min(1, 1 - (idle - root.last.idle) / (total - root.last.total)))
                root.loads = root.loads.concat([root.load]).slice(-root.keep)
            }
            root.last = { idle: idle, total: total }
        }
        const has = name => { const m = new RegExp("^" + name + ":\\s+(\\d+)", "m").exec(meminfo.text()); return m ? Number(m[1]) * 1024 : 0 }
        const total = has("MemTotal")
        if (total > 0) {
            root.memoryTotal = total
            root.memoryUsed = total - has("MemAvailable")
            root.memory = root.memoryUsed / total
            root.memories = root.memories.concat([root.memory]).slice(-root.keep)
        }
    }
}
