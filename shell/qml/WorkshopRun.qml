// A run of the tests, drawn as a process on the canvas: the quick steps, the machines beside each other, the check and
// the yes. On the dashboard it shows how far it is; enlarged one chooses what is tested, moves the canvas and opens a
// machine.
pragma ComponentBehavior: Bound
import QtQuick
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root

    property WorkshopTile tile
    readonly property var of: WorkshopStore.of

    // ------------------------------------------------------------ where the fields stand
    /// Only what the drawing is made of. What happens in the fields comes many times a minute and must not draw it anew
    readonly property string shape: JSON.stringify((of?.fields ?? []).map(f => ({ id: f.id, title: f.title, group: f.group })))
    readonly property var nodes: JSON.parse(shape)
    readonly property int headSmall: 84
    readonly property int headLarge: 146
    /// Both ways to lay it out, for the tile and for the whole window. While it grows it goes from one to the other
    readonly property var small: lay(tile.place.width, tile.place.height - headSmall - 10, 1.25)
    readonly property var large: lay(tile.full.width, tile.full.height - headLarge - 10, 1.4)

    function lay(wide, high, largest) {
        const quick = nodes.filter(n => n.group === "quick"), machines = nodes.filter(n => n.group === "machine"), last = nodes.filter(n => n.group === "last")
        const line = machines.length === 0 || wide >= 1800, columns = []
        // Fields after each other share a column where there is no room for one line
        if (line) for (const n of quick) columns.push({ of: [n] }); else columns.push({ of: quick, chain: true })
        if (machines.length > 0) columns.push({ of: machines })
        if (line) for (const n of last) columns.push({ of: [n] }); else if (last.length > 0) columns.push({ of: last, chain: true })
        const wideOf = c => c.of[0].group === "machine" ? 340 : 190, highOf = n => n.group === "machine" ? 124 : 72
        const tall = c => c.of.reduce((s, n) => s + highOf(n) + (c.chain ? 38 : 22), c.chain ? -38 : -22)
        const all = columns.reduce((s, c) => s + wideOf(c), 0), most = Math.max(...columns.map(tall))
        const scale = Math.min(largest, (high - 12) / most, (wide - 2 * 26) / (all + 56 * (columns.length - 1)))
        const w = wide / scale, h = high / scale, gap = Math.max(56, Math.min(118, (w - 72 - all) / Math.max(1, columns.length - 1)))
        const places = {}, ways = []
        let x = (w - all - gap * (columns.length - 1)) / 2
        for (const c of columns) {
            let y = (h - tall(c)) / 2
            for (const n of c.of) { places[n.id] = { x: x * scale, y: y * scale, width: wideOf(c), height: highOf(n), scale: scale }; y += highOf(n) + (c.chain ? 38 : 22) }
            x += wideOf(c) + gap
        }
        const way = (from, to, down) => {
            const a = places[from.id], b = places[to.id]
            if (down) { const mx = a.x + a.width * scale / 2, y1 = a.y + a.height * scale, y2 = b.y - 5, half = (y2 - y1) / 2; return { from: from, to: to, p: [mx, y1, mx, y1 + half, mx, y2 - half, mx, y2] } }
            const x1 = a.x + a.width * scale, y1 = a.y + a.height * scale / 2, x2 = b.x - 5, y2 = b.y + b.height * scale / 2, half = Math.max(30 * scale, (x2 - x1) / 2)
            return { from: from, to: to, p: [x1, y1, x1 + half, y1, x2 - half, y2, x2, y2] }
        }
        columns.forEach((c, i) => {
            if (c.chain) for (let k = 1; k < c.of.length; k++) ways.push(way(c.of[k - 1], c.of[k], true))
            const next = columns[i + 1]
            if (!next) return
            for (const a of c.chain ? c.of.slice(-1) : c.of) for (const b of next.chain ? next.of.slice(0, 1) : next.of) ways.push(way(a, b, false))
        })
        return { places: places, ways: ways }
    }
    function placeOf(id) {
        const a = small.places[id], b = large.places[id]
        if (!a || !b) return { x: 0, y: 0, width: 0, height: 0, scale: 1 }
        return { x: tile.mix(a.x, b.x), y: tile.mix(a.y, b.y), width: a.width, height: a.height, scale: tile.mix(a.scale, b.scale) }
    }

    // ------------------------------------------------------------ the canvas
    readonly property real above: tile.mix(headSmall, headLarge)
    property real sx: 0
    property real sy: 0
    Connections { target: root.tile; function onOpenChanged() { if (!root.tile.open) back.start() } }
    Item {
        anchors { fill: parent; topMargin: root.above }
        DragHandler {
            id: drag
            target: null
            enabled: root.tile.open && WorkshopStore.machine === ""
            property point begun
            onActiveChanged: if (active) begun = Qt.point(root.sx, root.sy)
            onTranslationChanged: if (active) { back.stop(); root.sx = begun.x + translation.x; root.sy = begun.y + translation.y }
            cursorShape: active ? Qt.ClosedHandCursor : Qt.ArrowCursor
        }
    }
    ParallelAnimation {
        id: back
        NumberAnimation { target: root; property: "sx"; to: 0; duration: Theme.durSlow; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "sy"; to: 0; duration: Theme.durSlow; easing.type: Easing.OutCubic }
    }
    WorkshopGrid {
        id: grid
        anchors { fill: parent; margins: Theme.lineHair }
        shift: Qt.point(root.sx, root.sy)
        edge: Qt.point(root.above - 4, 0)
        lights: root.nodes.filter(n => ["running", "failed"].includes(WorkshopStore.stateOf(WorkshopStore.live[n.id]))).map(n => {
            const p = root.placeOf(n.id)
            return { x: p.x + root.sx, y: p.y + root.above + root.sy, width: p.width * p.scale, height: p.height * p.scale, power: WorkshopStore.stateOf(WorkshopStore.live[n.id]) === "failed" ? -0.8 : 0.62 }
        })
    }
    Item {
        id: canvas
        x: root.sx
        y: root.above + root.sy
        opacity: 1 - 0.8 * plate.grown
        Repeater {
            model: root.small.ways.length
            WorkshopWay {
                required property int index
                readonly property var a: root.small.ways[index]
                readonly property var b: root.large.ways[index]
                p: a && b ? a.p.map((v, i) => root.tile.mix(v, b.p[i])) : [0, 0, 0, 0, 0, 0, 0, 0]
                lit: !!a && WorkshopStore.stateOf(WorkshopStore.live[a.from.id]) === "passed"
                flows: !!a && WorkshopStore.stateOf(WorkshopStore.live[a.to.id]) === "running" && a.to.id !== "yes"
            }
        }
        Repeater {
            model: root.nodes
            WorkshopNode {
                required property var modelData
                readonly property var at: root.placeOf(modelData.id)
                node: modelData
                x: at.x
                y: at.y
                width: at.width
                height: at.height
                scale: at.scale
                transformOrigin: Item.TopLeft
                opens: root.tile.open && WorkshopStore.machine === ""
                // The plate that grows out of it stands in its place
                opacity: plate.node === modelData.id && plate.grown > 0 ? 0 : 1
                onDone: grid.ring(x + root.sx + width * at.scale / 2, y + root.above + root.sy + height * at.scale / 2)
                onClicked: if (!asks) WorkshopStore.machine = modelData.id; else WorkshopStore.ask(WorkshopStore.wanted.id)
            }
        }
    }
    Button { visible: root.tile.open && Math.hypot(root.sx, root.sy) > 40 && !drag.active && WorkshopStore.machine === ""; anchors { right: parent.right; bottom: parent.bottom; margins: Theme.space4 } text: "Back to the middle"; onClicked: back.start() }

    // ------------------------------------------------------------ what is tested
    EmptyState {
        visible: WorkshopStore.read && !root.of
        anchors.centerIn: parent
        title: "Nothing was tested yet"
        text: "A run begins in a folder with a workshop.toml: strix-workshop run main"
    }
    Label { id: title; x: Theme.space4 + 2; y: Theme.space3; text: root.of?.name ?? ""; textStyle: "title-lg" }
    Column {
        anchors { left: title.right; leftMargin: Theme.space4; right: figures.left; rightMargin: Theme.space4; top: title.top; topMargin: Theme.space1 }
        visible: !!root.of
        Label { width: parent.width; text: root.of?.subject ?? ""; elide: Text.ElideRight }
        Label { width: parent.width; text: root.of ? root.of.commit + (root.of.branch !== "" ? " on " + root.of.branch : "") + (root.of.open > 0 ? ", " + (root.of.open === 1 ? "one file" : root.of.open + " files") + " not committed" : "") : ""; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
    }
    Row {
        id: figures
        // Beside the button in the corner
        anchors { right: parent.right; rightMargin: Theme.control + Theme.space5; top: title.top }
        visible: !!root.of
        spacing: Theme.space4
        Column {
            anchors.verticalCenter: parent.verticalCenter
            Label {
                anchors.right: parent.right
                readonly property real togo: WorkshopStore.togo
                text: WorkshopStore.bad ? "Stopped at a fault" : WorkshopStore.gaming ? "Goes on after the game" : root.of?.waits ? "Waits for another run" : WorkshopStore.runs ? togo < 60 ? "Less than a minute to go" : "About " + Math.round(togo / 60) + " min to go" : root.of?.result === "green" ? "Green" : root.of?.result === "stopped" ? "Stopped" : "Broke off"
                color: WorkshopStore.bad ? Theme.error : Theme.text
            }
            Label { anchors.right: parent.right; text: Words.kind(root.of?.kind) + (WorkshopStore.runs || !root.of ? "" : ", " + Words.when(root.of.end, WorkshopStore.now)); textStyle: "caption"; color: Theme.textMuted }
        }
        Label { text: Words.clock(WorkshopStore.t); textStyle: "title-lg"; color: WorkshopStore.bad ? Theme.error : Theme.light }
    }
    Item {
        x: title.x
        y: 86
        width: parent.width - 2 * x
        height: Theme.control
        visible: opacity > 0 && !!root.of
        opacity: Math.max(0, 2 * root.tile.grown - 1)
        enabled: root.tile.open
        Row {
            spacing: Theme.space3
            Segmented { visible: WorkshopStore.names.length > 1; model: WorkshopStore.names; currentIndex: WorkshopStore.names.indexOf(root.of?.name); onActivated: index => WorkshopStore.repo = WorkshopStore.names[index] }
            // While it runs it says which run it is, and before that which one begins
            Segmented { enabled: !WorkshopStore.runs; model: WorkshopStore.kinds.map(k => k.title); currentIndex: WorkshopStore.kinds.findIndex(k => k.id === WorkshopStore.kind); onActivated: index => WorkshopStore.kind = WorkshopStore.kinds[index].id }
        }
        Row {
            anchors.right: parent.right
            Button { visible: WorkshopStore.runs; text: "Stop"; iconName: "square"; onClicked: WorkshopStore.stop() }
            Button { visible: !WorkshopStore.runs; text: root.of?.kind === WorkshopStore.kind ? "Run again" : "Run"; iconName: root.of?.kind === WorkshopStore.kind ? "refresh-cw" : "play"; onClicked: WorkshopStore.start() }
        }
    }

    // ------------------------------------------------------------ one machine, enlarged
    // look: pointer because it is the bare ground, and Escape does the same
    MouseArea { anchors { fill: parent; topMargin: root.above } enabled: WorkshopStore.machine !== ""; onClicked: WorkshopStore.machine = "" }
    WorkshopMachine {
        id: plate
        readonly property var home: root.placeOf(node)
        from: Qt.rect(home.x + root.sx, home.y + root.above + root.sy, home.width * home.scale, home.height * home.scale)
        readonly property real room: root.height - root.above - Theme.space4
        readonly property real high: Math.min(room, needs)
        to: Qt.rect(Math.max(Theme.space4, (root.width - 1240) / 2), root.above + (room - high) / 2, Math.min(1240, root.width - 2 * Theme.space4), high)
    }
}
