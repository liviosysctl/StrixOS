// What goes over the network, bytes a second in and out, from /proc/net/dev: the cards of the
// machine, not what runs inside it (bridges, tunnels, containers), which would count twice.
pragma Singleton
import QtQuick
import Quickshell.Io

Reader {
    id: root

    property real down: 0
    property real up: 0
    property var downs: []
    property var ups: []

    readonly property int keep: 90
    property var last: null

    onOnChanged: if (on) { root.last = null; Pulse.hurry() }
    Use { of: Pulse; when: root.on }
    Connections {
        target: Pulse
        enabled: root.on
        function onRead() { dev.reload() }
        function onShow() { root.take() }
    }
    FileView { id: dev; path: "/proc/net/dev"; printErrors: false }

    function take() {
        let down = 0, up = 0
        for (const line of dev.text().split("\n")) {
            const m = line.match(/^\s*([^:\s]+):\s*(.*)$/)
            if (!m || !/^(en|eth|wl|ww|usb)/.test(m[1])) continue
            const f = m[2].trim().split(/\s+/).map(Number)
            down += f[0]
            up += f[8]
        }
        const now = Date.now()
        if (root.last && now > root.last.at) {
            const s = (now - root.last.at) / 1000
            root.down = Math.max(0, (down - root.last.down) / s)
            root.up = Math.max(0, (up - root.last.up) / s)
            root.downs = root.downs.concat([root.down]).slice(-root.keep)
            root.ups = root.ups.concat([root.up]).slice(-root.keep)
        }
        root.last = { at: now, down: down, up: up }
    }
}
