// The timer of the desktop as a dial: turned to the minutes one wants, pressed to start and to
// stop. It goes on while the widget is off the desktop, and the lens on the plate shows it too.
import QtQuick
import Strix
import qs
import qs.widgets.parts

DeskWidget {
    id: widget

    // In the shelf it shows itself on its way, whatever the timer does
    readonly property int total: preview ? 25 * 60 : DeskBoard.timerTotal
    readonly property int rest: preview ? 18 * 60 + 20 : DeskBoard.timerLeft
    readonly property bool runs: !preview && DeskBoard.timerRunning
    readonly property bool begun: rest < total
    readonly property string words: runs ? DeskBoard.timerTitle : begun ? "Paused" : "Timer"
    readonly property var presets: [5, 15, 25, 45]

    component Toggle: Button {
        iconName: widget.runs ? "pause" : "play"
        text: widget.runs ? "Pause" : widget.begun ? "Go on" : "Start"
        variant: widget.runs ? "default" : "primary"
        onClicked: DeskBoard.timerRunning = !DeskBoard.timerRunning
    }
    component Back: IconButton {
        iconName: "rotate-cw"
        Accessible.name: "Set the timer back"
        // Kept in its place, so nothing beside it moves
        opacity: widget.begun ? 1 : 0
        enabled: widget.begun
        onClicked: DeskBoard.resetTimer()
    }
    component Presets: Repeater {
        model: widget.presets
        Button {
            required property int modelData
            text: String(modelData)
            Accessible.name: modelData + " minutes"
            variant: DeskBoard.timerTotal === modelData * 60 && DeskBoard.timerFor === "" ? "default" : "quiet"
            onClicked: { if (DeskBoard.timerRunning) DeskBoard.resetTimer(); DeskBoard.setTimer(modelData * 60) }
        }
    }

    Minutes {
        id: dial
        readonly property real size: widget.wide || widget.small ? parent.height : widget.tall ? parent.width : Math.min(parent.width, parent.height - Theme.control - Theme.space4)
        width: size
        height: size
        anchors.horizontalCenter: widget.wide ? undefined : parent.horizontalCenter
        seconds: widget.rest
        running: widget.runs
        onTurned: seconds => { if (DeskBoard.timerFor !== "") DeskBoard.resetTimer(); DeskBoard.setTimer(seconds) }
        onPressed: DeskBoard.timerRunning = !DeskBoard.timerRunning
        Column {
            anchors.centerIn: parent
            spacing: widget.large ? Theme.space2 : Theme.space1
            Figure {
                visible: !widget.wide
                anchors.horizontalCenter: parent.horizontalCenter
                pixelSize: widget.large ? 60 : 28
                value: DeskBoard.clock(widget.rest)
            }
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: widget.runs ? "pause" : "play"
                size: widget.wide ? 24 : widget.large ? 20 : 16
                color: widget.wide ? Theme.text : Theme.textMuted
            }
        }
    }

    // Light goes around the plate as long as the time runs: once a minute, a step with every second, as a hand
    // does. Moving all the time it would have the whole desktop drawn anew at the full rate of the screen
    Beam { parent: widget; radius: widget.radius; running: widget.runs && widget.live; at: Theme.reducedMotion ? 0 : 1 - widget.rest % 60 / 60 }

    // Beside the dial
    Item {
        visible: widget.wide
        x: dial.width + Theme.space5
        width: parent.width - x
        height: parent.height
        Reading { width: parent.width; caption: widget.words; value: DeskBoard.clock(widget.rest) }
        Row {
            anchors.bottom: parent.bottom
            spacing: Theme.space1
            Toggle {}
            Back {}
        }
    }
    // Under it
    Column {
        visible: widget.tall
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Theme.space3
        Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: widget.begun ? widget.words : "Minutes"; textStyle: "caption"; color: Theme.textMuted }
        Grid {
            anchors.horizontalCenter: parent.horizontalCenter
            columns: 2
            columnSpacing: Theme.space2
            rowSpacing: Theme.space1
            Presets {}
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Toggle {}
            Back { visible: widget.begun }
        }
    }
    Item {
        visible: widget.large
        anchors.bottom: parent.bottom
        width: parent.width
        height: Theme.control
        Row { spacing: Theme.space1; Presets {} }
        Row { anchors.right: parent.right; Back {} Toggle {} }
    }
}
