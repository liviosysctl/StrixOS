// Apps to start with one press, each a tile. A full widget gives each one cell of the grid, so its icons stand
// under those of its neighbours; fewer apps share the room and grow with it. Until some are chosen,
// the usual ones stand here.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    /// Ids of desktop entries, in their order
    property var apps: []

    readonly property int room: cols * rows
    readonly property var all: DesktopEntries.applications.values
    readonly property var usual: {
        const has = (e, c) => (e.categories || []).indexOf(c) >= 0, out = []
        // Where the desktop knows a default it stands here; else the first by name, the same every time
        const opens = { WebBrowser: "x-scheme-handler/https", FileManager: "inode/directory", Email: "x-scheme-handler/mailto", Audio: "audio/mpeg", Graphics: "image/png", Video: "video/mp4", Development: "text/plain" }
        const can = widget.all.filter(e => !e.noDisplay && !e.runInTerminal).sort((a, b) => a.id < b.id ? -1 : 1)
        for (const c of ["WebBrowser", "TerminalEmulator", "FileManager", "Email", "InstantMessaging", "Music", "Audio", "Game", "Office", "Graphics", "Video", "Development"]) {
            const first = opens[c] ? Defaults.of(opens[c]) : ""
            const e = can.find(e => first && e.id === first && out.indexOf(e) < 0) || can.find(e => has(e, c) && out.indexOf(e) < 0)
            if (e) out.push(e)
        }
        return out
    }
    /// What stands on it: the options add to it and take from it
    readonly property var chosen: apps && apps.length ? apps.map(id => all.find(e => e.id === id)).filter(e => e) : usual.slice(0, room)

    /// Columns: as few as hold them all in cells that stay square
    readonly property int columns: {
        const n = Math.min(chosen.length, room)
        for (let c = 1; c < cols; c++) if (c * Math.floor(rows * c / cols) >= n) return c
        return cols
    }
    readonly property int lines: Math.max(1, Math.ceil(Math.min(chosen.length, room) / columns))

    Nothing { visible: widget.chosen.length === 0; iconName: "layout-grid"; title: "No apps"; text: widget.small ? "" : "Choose which ones stand here."; action: "Choose"; onTriggered: widget.setup() }

    /// A name without what is the same in all of its kind, for where the whole one has no room
    function brief(name) {
        const cut = name.replace(/\s*\([^)]*\)$/, "").replace(/\s+(Web Browser|Browser|Media Player|Music Player|Terminal|Desktop|App)$/, "").replace(/^(Google|Mozilla|Microsoft|GNOME|KDE)\s+/, "")
        return cut === "" ? name : cut
    }

    Grid {
        id: grid
        // The tiles reach into the edge, so their corners run along with those of the plate
        anchors { fill: parent; margins: Theme.space2 - widget.padding }
        columns: widget.columns
        spacing: Theme.space1
        Repeater {
            model: widget.chosen.slice(0, widget.room)
            // The tile of the design system: it lifts off towards the light under the pointer
            AppTile {
                id: app
                required property var modelData
                width: (grid.width - (widget.columns - 1) * grid.spacing) / widget.columns
                height: (grid.height - (widget.lines - 1) * grid.spacing) / widget.lines
                // While the desktop is arranged, and in the shelf, it looks as it does at work
                opacity: 1
                named: true
                edge: 0.45
                text: whole.advanceWidth + Theme.space1 > width - 2 * (little ? Theme.space1 : Theme.space3) ? widget.brief(modelData.name) : modelData.name
                TextMetrics { id: whole; text: app.modelData.name; font: Qt.font({ family: face.family, pixelSize: face.pixelSize, weight: face.weight }) }
                readonly property var face: Theme.styles[little ? "micro" : "heading"]
                Accessible.name: "Open " + modelData.name
                picture: Quickshell.iconPath(modelData.icon || "", true)
                // An app without a picture of its own
                iconName: "app-window"
                onClicked: { bounce.restart(); modelData.execute() }
                // It has been heard: programs take a moment to show their window
                SequentialAnimation on opacity { id: bounce; running: false; NumberAnimation { to: 0.35; duration: Theme.durBase } PauseAnimation { duration: Theme.durSlow } NumberAnimation { to: 1; duration: Theme.durSlow } }
            }
        }
    }
}
