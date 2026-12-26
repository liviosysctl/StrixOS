// Work in rounds: a stretch of work, a break, and after the last round a long one. It runs on the
// timer of the desktop (read/Focus) and names what is on: the round, the time left and what comes next.
import QtQuick
import Strix
import qs
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    property int work: 25
    property int brief: 5
    property int rest: 15
    property int rounds: 4

    // The options stand in the widget, the rounds in Focus: one set of them for the whole desktop
    function hand() { if (preview) return; Focus.work = work; Focus.brief = brief; Focus.rest = rest; Focus.rounds = rounds }
    onWorkChanged: hand()
    onBriefChanged: hand()
    onRestChanged: hand()
    onRoundsChanged: hand()
    onPreviewChanged: hand()

    readonly property string next: Focus.phase !== "work" ? "Then round " + (Focus.phase === "long" || Focus.round >= rounds ? 1 : Focus.round + 1)
        : Focus.round >= rounds ? "Then " + rest + " min off" : "Then " + brief + " min off"

    // The rounds as moons: full when done, the one that runs fills up, those to come are new
    component Rounds: Row {
        spacing: Theme.space2
        Repeater {
            model: widget.rounds
            Phase {
                required property int index
                readonly property bool done: index + 1 < Focus.round || (index + 1 === Focus.round && Focus.phase !== "work")
                readonly property bool now: index + 1 === Focus.round && Focus.phase === "work"
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.space3
                full: done ? 1 : now ? widget.passed : 0
                ring: Theme.alpha(Theme.text, now ? 1 : 0.45)
                glow: now && Focus.running ? 1 : 0.3
            }
        }
    }
    // Light goes around the plate while a stretch runs, as with the timer
    Beam { parent: widget; radius: widget.radius; running: Focus.running && widget.live && !widget.preview; at: Theme.reducedMotion ? 0 : 1 - Focus.left % 60 / 60 }
    component Go: Button {
        iconName: Focus.running ? "pause" : "play"
        text: Focus.running ? "Pause" : Focus.active ? "Go on" : "Start"
        variant: Focus.running ? "default" : "primary"
        onClicked: Focus.toggle()
    }
    component Skip: IconButton { iconName: "skip-forward"; Accessible.name: "Skip to the next one"; onClicked: Focus.skip() }
    component Again: IconButton { iconName: "rotate-cw"; Accessible.name: "Begin again with round 1"; onClicked: Focus.reset() }

    readonly property real passed: Focus.length > 0 ? 1 - Focus.left / Focus.length : 0

    Reading {
        id: head
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        caption: Focus.words
        detail: widget.large ? widget.next : ""
        value: DeskBoard.clock(Focus.left)
        visible: !widget.large
    }
    // Small: the figure, the rounds and the one button
    Rounds { visible: widget.small; anchors { left: parent.left; verticalCenter: go.verticalCenter } }
    IconButton {
        id: go
        visible: widget.small
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: -Theme.space2 }
        iconName: Focus.running ? "pause" : "play"
        Accessible.name: Focus.running ? "Pause" : "Start"
        onClicked: Focus.toggle()
    }

    // Wide: what is done of it beside the figure
    Item {
        visible: widget.wide
        anchors.right: parent.right
        width: (parent.width - Theme.space5) / 2
        height: parent.height
        Rounds { height: 16 }
        Store { anchors.bottom: parent.bottom; width: parent.width; strokes: 40; high: 2; value: widget.passed; note: widget.next }
    }
    Row { visible: widget.wide; anchors.bottom: parent.bottom; spacing: Theme.space1; Go {} Skip {} Again { visible: widget.cols > 3 } }

    // Tall
    Column {
        id: way
        visible: widget.tall
        anchors { top: head.bottom; topMargin: Theme.space3 }
        width: parent.width
        spacing: Theme.space4
        Rounds { height: Theme.space3 }
        // The strokes take the room there is
        Store { width: parent.width; strokes: Math.max(48, widget.height - 32 - way.y - 24 - 24 - Theme.control - Theme.space5); high: 2; value: widget.passed; note: widget.next }
    }
    Column {
        visible: widget.tall
        anchors.bottom: parent.bottom
        Row { spacing: Theme.space1; Go {} Skip {} }
    }

    // Large: the time over the whole width
    Item {
        visible: widget.large
        anchors.fill: parent
        Label { text: Focus.words; textStyle: "caption"; color: Theme.textMuted }
        Rounds { anchors.right: parent.right; height: 16 }
        Figure { id: big; y: Math.max(20, (parent.height - 56 - 48) / 2 - middle); textStyle: "clock"; pixelSize: Math.min(132, Math.round(parent.width / 2.2)); value: DeskBoard.clock(Focus.left) }
        Store { anchors { bottom: tools.top; bottomMargin: Theme.space4 } width: parent.width; strokes: 32; high: 2; value: widget.passed; note: widget.next; aside: Math.round(Focus.length / 60) + " min" }
        Row { id: tools; anchors.bottom: parent.bottom; spacing: Theme.space1; Go {} Skip {} Again {} }
    }
}
