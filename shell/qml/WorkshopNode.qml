// One field of a run: a step by itself, or a machine that goes through many. A moon says how far it is, a machine also
// shows its steps on a field of dots.
import QtQuick
import QtQuick.Templates as T
import Strix
import "WorkshopWords.js" as Words

T.AbstractButton {
    id: root

    property var node
    readonly property bool machine: node.group === "machine"
    /// What happens in it
    readonly property var live: WorkshopStore.live[node.id] ?? null
    readonly property string status: WorkshopStore.stateOf(live)
    readonly property var steps: machine ? WorkshopStore.stepsOf(live) : []
    /// How many are done, and the one it is at or failed in
    readonly property int step: steps.filter(s => s.state === "ok" || s.state === "failed").length
    readonly property string at: (steps.find(s => s.state === "failed") ?? steps.find(s => s.state === "begins") ?? steps[Math.max(0, step - 1)])?.title ?? ""
    readonly property bool asks: node.id === "yes" && status === "running"
    readonly property bool failed: status === "failed"
    readonly property bool on: status === "running"
    readonly property real spent: WorkshopStore.spent(live)
    /// It can be pressed: only in the open tile
    property bool opens: false
    signal done()
    onStatusChanged: if (status === "passed" || status === "failed") done()
    onStepChanged: if (machine && on && step > 0) done()

    readonly property string word: {
        if (asks) return "Is asked for"
        if (status === "passed") return node.id === "yes" ? "Given" : node.id === "check" ? "Found nothing" : Words.took(spent)
        if (failed) return "Fault"
        if (on) return Words.clock(spent)
        if (live?.begin) return "Stopped"
        if (WorkshopStore.gaming && machine) return "A game runs"
        return WorkshopStore.runs || !machine && live?.group === "last" && WorkshopStore.of?.result === "green" ? "Waits" : "Not begun"
    }

    implicitWidth: machine ? 340 : 190
    implicitHeight: machine ? 124 : 72
    // A step that went wrong can be opened as well: there stands why
    enabled: (machine || failed) && opens || asks
    hoverEnabled: true
    HoverHandler { enabled: root.enabled; cursorShape: Qt.PointingHandCursor }
    Accessible.name: node.title + ", " + word

    background: Rectangle {
        radius: 13
        color: root.asks ? Theme.light : Theme.mix(Theme.surface, Theme.text, root.enabled && root.hovered ? 0.1 : root.status === "waiting" ? 0.03 : 0.06)
        border.width: root.on || root.failed ? 1.5 : 1.25
        border.color: root.failed ? Theme.error : root.on ? Theme.light : root.enabled && root.hovered || root.visualFocus ? Theme.light : Theme.alpha(Theme.text, root.status === "waiting" ? 0.12 : 0.24)
        Behavior on color { ColorAnimation { duration: Theme.durBase } }
        Behavior on border.color { ColorAnimation { duration: Theme.durBase } }
        Lit { radius: 13; visible: root.on && !root.asks; lies: 1.1; answers: false }
    }

    contentItem: Item {
        Phase {
            id: moon
            x: Theme.space3 + 2
            y: root.machine ? Theme.space3 + 3 : (parent.height - height) / 2
            width: 18
            height: 18
            visible: !root.asks
            full: root.status === "passed" ? 1 : root.failed ? 0.5 : root.on ? Math.min(0.94, root.spent / Math.max(1, root.live?.takes ?? 0, root.spent)) : 0
            ink: root.failed ? Theme.error : Theme.light
            ring: root.failed ? Theme.error : Theme.alpha(Theme.light, root.status === "waiting" ? 0.3 : 0.6)
            glow: root.on ? 1 : 0.4
        }
        Icon { visible: root.asks; x: moon.x; anchors.verticalCenter: parent.verticalCenter; name: "inbox"; color: Theme.inkOnLight }

        Label {
            id: name
            x: moon.x + moon.width + Theme.space3
            y: root.machine ? Theme.space3 : Theme.space3 + 1
            width: root.width - x - (root.machine ? time.implicitWidth + 2 * Theme.space3 : Theme.space2)
            text: root.node.title
            textStyle: "label"
            color: root.asks ? Theme.inkOnLight : root.status === "waiting" ? Theme.textMuted : Theme.text
            elide: Text.ElideRight
        }
        Label {
            id: time
            x: root.machine ? root.width - implicitWidth - Theme.space3 - 2 : name.x
            y: root.machine ? Theme.space3 + 2 : name.y + name.height - 1
            text: root.word
            textStyle: "caption"
            color: root.failed ? Theme.error : root.asks ? Theme.inkOnLight : root.on ? Theme.text : root.status === "waiting" ? Theme.textFaint : Theme.textMuted
        }
        Label {
            visible: root.machine
            x: name.x
            y: name.y + name.height - 1
            width: root.width - x - Theme.space3
            text: root.failed || root.on ? root.at : root.steps.length === 0 ? "" : root.steps.length + " steps"
            textStyle: "caption"
            color: root.failed ? Theme.error : Theme.textMuted
            elide: Text.ElideRight
        }
        Loader {
            active: root.machine
            x: Theme.space3
            y: 66
            width: root.width - 2 * Theme.space3
            height: 44
            sourceComponent: WorkshopMatrix { all: Math.max(1, root.steps.length); step: root.failed ? Math.max(0, root.steps.findIndex(s => s.state === "failed")) : root.status === "passed" ? all : root.step; on: root.on; stuck: root.failed }
        }
    }
}
