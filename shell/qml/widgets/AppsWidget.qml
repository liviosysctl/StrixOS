// Apps to start with one press. A full widget gives each one cell of the grid, so its icons stand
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
    readonly property int iconSize: Math.min(72, Math.round(40 * cols / columns))

    Nothing { visible: widget.chosen.length === 0; iconName: "layout-grid"; title: "No apps"; text: widget.small ? "" : "Choose which ones stand here."; action: "Choose"; onTriggered: widget.setup() }

    /// A name without what is the same in all of its kind, for where the whole one has no room
    function brief(name) {
        const cut = name.replace(/\s*\([^)]*\)$/, "").replace(/\s+(Web Browser|Browser|Media Player|Music Player|Terminal|Desktop|App)$/, "").replace(/^(Google|Mozilla|Microsoft|GNOME|KDE)\s+/, "")
        return cut === "" ? name : cut
    }
    FontMetrics { id: measure; font.family: Theme.styles.micro.family; font.pixelSize: Theme.styles.micro.pixelSize; font.weight: Theme.styles.micro.weight }

    Grid {
        id: grid
        // The hover plates reach into the edge, the icons stand on the inset
        anchors { fill: parent; margins: -Theme.space2 }
        columns: widget.columns
        Repeater {
            model: widget.chosen.slice(0, widget.room)
            Item {
                id: app
                required property var modelData
                width: grid.width / widget.columns
                height: grid.height / widget.lines
                Accessible.role: Accessible.Button
                Accessible.name: "Open " + modelData.name
                Accessible.onPressAction: start()
                function start() { bounce.restart(); modelData.execute() }
                Rectangle {
                    anchors { fill: parent; margins: 1 }
                    radius: Theme.radiusMd
                    color: Theme.alpha(Theme.text, tap.pressed ? 0.14 : over.hovered ? 0.08 : 0)
                    Behavior on color { ColorAnimation { duration: Theme.durFast } }
                }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: app.start() }
                Image {
                    id: icon
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.round((parent.height - height - 16) / 2)
                    width: widget.iconSize
                    height: width
                    sourceSize: Qt.size(2 * width, 2 * width)
                    asynchronous: true
                    source: Quickshell.iconPath(app.modelData.icon || "", true)
                    scale: tap.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    // An app without a picture of its own: the first letter of its name
                    // look: plate because it stands for the picture of an app, which is a tile too
                    Rectangle {
                        anchors.fill: parent
                        visible: icon.status !== Image.Ready && icon.status !== Image.Loading
                        radius: Theme.radiusLg / 2 + 2
                        color: Theme.surfaceRaised
                        border.width: Theme.lineHair
                        border.color: Theme.glassEdge
                        Label { anchors.centerIn: parent; text: app.modelData.name.charAt(0).toUpperCase(); textStyle: "title" }
                    }
                    // It has been heard: programs take a moment to show their window
                    SequentialAnimation on opacity { id: bounce; running: false; NumberAnimation { to: 0.35; duration: Theme.durBase } PauseAnimation { duration: Theme.durSlow } NumberAnimation { to: 1; duration: Theme.durSlow } }
                }
                Label { anchors { top: icon.bottom; topMargin: 2; horizontalCenter: parent.horizontalCenter } width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: measure.advanceWidth(app.modelData.name) > width ? widget.brief(app.modelData.name) : app.modelData.name; textStyle: "micro"; color: over.hovered ? Theme.text : Theme.textMuted }
            }
        }
    }
}
