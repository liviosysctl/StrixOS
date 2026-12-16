// The widgets of the desktop on their grid (WidgetGrid in StrixUI), over the plate. Each covers
// whole cells and stands anywhere; `widgets arrange` (ipc, and "Arrange widgets" in the search)
// lets them be put on, taken off, moved and sized.
// The layout is ~/.config/strix/widgets.json, watched, so a change by hand or by the assistant
// shows at once:
//   [{ "id": "system", "type": "system", "col": 0, "row": 0, "w": 4, "h": 2, "folded": false }]
// An entry may bring a `source`, a QML file whose root is a Widget, and `props` for it: that is
// how a widget from outside comes onto the desktop. Until the file exists the desktop shows the
// system and what is playing, at its left edge.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Strix

Item {
    id: root

    property bool arranging: false
    property var layout: []
    /// What the file held when it was last read or written: its own echo changes nothing
    property string written: ""

    IpcHandler {
        target: "widgets"
        function arrange(): void { root.arranging = !root.arranging }
        function isArranging(): bool { return root.arranging }
        function count(): int { return root.layout.length }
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

    // Processor and memory, read while the widget is on the desktop
    Component {
        id: system
        Widget {
            id: widget
            title: "System"
            summary: Math.round(100 * load) + " % processor"
            property real load: 0
            property real memory: 0
            property var last: null
            FileView { id: stat; path: "/proc/stat"; printErrors: false }
            FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }
            Timer {
                interval: 2000
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: {
                    stat.reload()
                    meminfo.reload()
                    const cpu = (stat.text().split("\n")[0] || "").trim().split(/\s+/).slice(1).map(Number)
                    if (cpu.length >= 5) {
                        const idle = cpu[3] + cpu[4], total = cpu.reduce((a, b) => a + b, 0)
                        if (widget.last && total > widget.last.total)
                            widget.load = 1 - (idle - widget.last.idle) / (total - widget.last.total)
                        widget.last = { idle: idle, total: total }
                    }
                    const mem = {}
                    for (const line of meminfo.text().split("\n")) {
                        const m = line.match(/^(\w+):\s+(\d+)/)
                        if (m) mem[m[1]] = Number(m[2])
                    }
                    if (mem.MemTotal) widget.memory = 1 - (mem.MemAvailable || 0) / mem.MemTotal
                }
            }
            Column {
                width: parent.width
                spacing: Theme.space3
                ProgressBar { width: parent.width; label: "Processor"; valueText: Math.round(100 * widget.load) + " %"; value: widget.load }
                ProgressBar { width: parent.width; label: "Memory"; valueText: Math.round(100 * widget.memory) + " %"; value: widget.memory }
            }
        }
    }

    // What is playing, with the buttons to hold it and to skip
    Component {
        id: playing
        Widget {
            id: widget
            readonly property var player: {
                const players = Mpris.players.values
                return players.find(p => p.isPlaying) || players[0] || null
            }
            title: "Now playing"
            summary: !player ? "Nothing" : player.isPlaying ? "Playing" : "Paused"
            Column {
                width: parent.width
                spacing: Theme.space2
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: widget.player ? widget.player.trackTitle || widget.player.identity : "Nothing is playing"
                    textStyle: "subtitle"
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    visible: text !== ""
                    text: widget.player ? widget.player.trackArtist : ""
                    textStyle: "caption"
                    color: Theme.textMuted
                }
                Row {
                    spacing: Theme.space1
                    IconButton { iconName: "skip-back"; enabled: !!widget.player && widget.player.canGoPrevious; onClicked: widget.player.previous() }
                    IconButton { iconName: widget.player && widget.player.isPlaying ? "pause" : "play"; enabled: !!widget.player && widget.player.canTogglePlaying; onClicked: widget.player.togglePlaying() }
                    IconButton { iconName: "skip-forward"; enabled: !!widget.player && widget.player.canGoNext; onClicked: widget.player.next() }
                }
            }
        }
    }

    WidgetGrid {
        anchors.fill: parent
        arranging: root.arranging
        types: ({ system: { name: "System", w: 4, h: 2, component: system }, playing: { name: "Now playing", w: 4, h: 2, component: playing } })
        layout: root.layout
        onChanged: (layout) => {
            root.layout = layout
            root.written = JSON.stringify(layout, null, 2) + "\n"
            store.setText(root.written)
        }
    }
}
