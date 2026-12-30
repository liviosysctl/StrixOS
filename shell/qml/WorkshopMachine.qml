// One machine, enlarged out of its field on the canvas: its steps on a larger field of dots and by name with their
// times, and what went wrong.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root

    /// Its field on the canvas, and what it grows to
    property rect from
    property rect to
    /// How high it has to be for everything in it
    readonly property real needs: flick.anchors.topMargin + body.height + Theme.space5
    readonly property bool open: WorkshopStore.machine !== ""
    /// Keeps the last one while it goes back
    property string node: ""
    Connections { target: WorkshopStore; function onMachineChanged() { if (WorkshopStore.machine !== "") { root.node = WorkshopStore.machine; flick.contentY = 0 } } }
    readonly property var of: WorkshopStore.live[node] ?? null
    readonly property bool machine: of?.group === "machine"
    readonly property string status: WorkshopStore.stateOf(of)
    readonly property bool failed: status === "failed"
    readonly property bool on: status === "running"
    readonly property var steps: WorkshopStore.stepsOf(of)
    readonly property int all: steps.length
    /// The step it is at, or failed in
    readonly property int at: { const i = steps.findIndex(s => s.state === "failed"), k = i >= 0 ? i : steps.findIndex(s => s.state === "begins"); return k >= 0 ? k : steps.filter(s => s.state === "ok").length }
    readonly property real spent: WorkshopStore.spent(of)
    /// The end of what the run wrote, read where there is a fault
    property var wrote: []
    readonly property string fault: open && failed ? WorkshopStore.of.id : ""
    onFaultChanged: if (fault !== "") WorkshopStore.request({ do: "log", run: fault, node: root.machine ? root.of.id : "" }, lines => wrote = lines)

    property real grown: open ? 1 : 0
    Behavior on grown { NumberAnimation { duration: Theme.durFlip; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    function mix(a, b) { return a + (b - a) * grown }
    x: mix(from.x, to.x)
    y: mix(from.y, to.y)
    width: mix(from.width, to.width)
    height: mix(from.height, to.height)
    visible: grown > 0

    Rectangle {
        anchors.fill: parent
        radius: root.mix(13, Theme.radiusLg)
        color: Theme.mix(Theme.surface, Theme.text, 0.045)
        border.width: 1.5
        border.color: root.failed ? Theme.error : root.on ? Theme.light : Theme.alpha(Theme.text, 0.24)
        Lit { radius: parent.radius; lies: 0.8 }
    }
    // Nothing under it is pressed
    MouseArea { anchors.fill: parent }

    Phase {
        id: moon
        x: Theme.space3 + 2 + 6 * root.grown
        y: Theme.space3 + 3 + 6 * root.grown
        width: 18
        height: 18
        full: root.status === "passed" ? 1 : root.failed ? 0.5 : root.on ? Math.min(0.94, root.spent / Math.max(1, root.of?.takes ?? 0, root.spent)) : 0
        ink: root.failed ? Theme.error : Theme.light
        ring: root.failed ? Theme.error : Theme.alpha(Theme.light, 0.6)
        glow: root.on ? 1 : 0.4
    }
    Label { id: name; x: moon.x + moon.width + Theme.space3; y: moon.y - 3; text: root.of?.title ?? ""; textStyle: root.grown > 0.5 ? "aside" : "label" }
    Label {
        x: name.x
        y: name.y + name.height
        width: root.width - x - 90
        text: !root.machine ? root.failed ? "It stopped here" : "" : root.all === 0 ? "Its steps are not known yet" : root.failed || root.on ? (root.steps[Math.min(root.at, root.all - 1)]?.title ?? "") + ", step " + (Math.min(root.at, root.all - 1) + 1) + " of " + root.all : root.all + " steps"
        textStyle: "caption"
        color: root.failed ? Theme.error : Theme.textMuted
        elide: Text.ElideRight
    }
    Label { anchors { right: shut.left; rightMargin: Theme.space3; verticalCenter: shut.verticalCenter } text: root.failed ? "Fault after " + Words.clock(root.spent) : root.status === "passed" ? Words.took(root.spent) : root.on ? Words.clock(root.spent) : root.of?.begin ? "Stopped" : WorkshopStore.runs ? "Waits" : "Not begun"; textStyle: root.grown > 0.5 ? "aside" : "caption"; color: root.failed ? Theme.error : Theme.light }
    IconButton { id: shut; anchors { right: parent.right; top: parent.top; margins: Theme.space3 } opacity: root.grown; iconName: "x"; Accessible.name: "Back to the run"; onClicked: WorkshopStore.machine = "" }

    WorkshopMatrix {
        id: dots
        visible: root.machine
        x: root.mix(Theme.space3, Theme.space5)
        y: root.mix(66, 84)
        width: root.width - 2 * x
        height: root.mix(44, 90)
        pitch: root.mix(7.2, 9)
        all: Math.max(1, root.all)
        step: root.status === "passed" ? all : root.at
        on: root.on
        stuck: root.failed
    }

    Flickable {
        id: flick
        anchors { fill: parent; leftMargin: Theme.space5; rightMargin: Theme.space5; topMargin: root.machine ? 196 : 92; bottomMargin: Theme.space3 }
        opacity: Math.max(0, 3 * root.grown - 2)
        visible: opacity > 0
        contentHeight: body.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: body
            // As wide as it will be, so nothing breaks anew while it grows
            width: root.to.width - 2 * Theme.space5
            spacing: Theme.space4

            Row {
                width: parent.width
                visible: root.failed
                spacing: Theme.space5
                Column {
                    width: Math.round(parent.width * 0.38)
                    spacing: Theme.space3
                    Notice { width: parent.width; kind: "error"; word: "Fault"; text: root.of?.why ?? "" }
                    Button { text: "Copy it"; iconName: "copy"; onClicked: Quickshell.clipboardText = [WorkshopStore.of.name + " " + WorkshopStore.of.commit + ", " + root.of.title + ", " + (root.steps[root.at]?.title ?? ""), root.of.why ?? ""].concat(root.wrote.slice(-60)).join("\n") }
                }
                LogStream {
                    width: parent.width - Math.round(parent.width * 0.38) - Theme.space5
                    height: 176
                    title: root.machine ? "What the machine wrote" : "What the run wrote"
                    readonly property var wrote: root.wrote
                    onWroteChanged: { lines.clear(); for (const l of wrote) add({ time: "", host: "", level: /error|FAILED|panicked/.test(l) ? "error" : "info", text: l }) }
                }
            }

            Grid {
                id: names
                width: parent.width
                readonly property int across: Math.max(1, Math.floor(width / 350))
                rows: Math.max(1, Math.ceil(root.all / across))
                flow: Grid.TopToBottom
                columnSpacing: Theme.space5
                Repeater {
                    model: root.steps
                    Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property string state: modelData.state === "ok" ? "passed" : modelData.state === "failed" ? "failed" : modelData.state === "begins" && root.on ? "running" : "waiting"
                        width: (names.width - (names.across - 1) * names.columnSpacing) / names.across
                        height: 32
                        Phase {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 3
                            width: 13
                            height: 13
                            full: row.state === "passed" ? 1 : row.state === "waiting" ? 0 : 0.5
                            glow: row.state === "running" ? 1 : 0
                            ink: row.state === "failed" ? Theme.error : Theme.light
                            ring: Theme.alpha(row.state === "failed" ? Theme.error : Theme.light, row.state === "waiting" ? 0.3 : 0.6)
                        }
                        Label { x: 28; width: parent.width - x - took.implicitWidth - Theme.space2; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.title || "Step " + (row.index + 1); color: row.state === "failed" ? Theme.error : row.state === "waiting" ? Theme.textFaint : Theme.text; elide: Text.ElideRight }
                        Label { id: took; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: row.state === "passed" ? Words.took((row.modelData.end - row.modelData.begin) / 1000) : row.state === "running" ? Words.clock((WorkshopStore.now - row.modelData.begin) / 1000) : row.state === "failed" ? "Fault" : ""; textStyle: "caption"; color: row.state === "failed" ? Theme.error : Theme.textMuted }
                    }
                }
            }
        }
    }
}
