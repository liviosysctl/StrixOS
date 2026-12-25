// A job of the machine as it goes (StrixAppUpdateJob): its steps, how far the download and the
// build are, and on demand its log. For the page of the update and for that of an app.
import QtQuick
import Strix
import "StrixAppUpdateWords.js" as Words

Column {
    id: root

    required property var job
    readonly property var state: job.state
    readonly property bool failed: !!state && !!state.end && state.end.code !== 0
    property bool log: false

    width: parent ? parent.width : 0
    spacing: Theme.space4

    /// Counts the time while it runs
    property real now: Date.now() / 1000
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.visible && root.job.running; onTriggered: root.now = Date.now() / 1000 }

    Column {
        width: parent.width
        spacing: Theme.space1
        Repeater {
            model: root.state && !root.job.starting ? root.state.steps : []
            Item {
                id: line
                required property var modelData
                readonly property string is: modelData.state
                width: parent.width
                height: 28
                Icon {
                    id: mark
                    anchors.verticalCenter: parent.verticalCenter
                    visible: name !== ""
                    name: line.is === "done" ? "check" : line.is === "failed" ? "x" : line.is === "now" ? "chevron-right" : line.is === "skipped" ? "minus" : ""
                    color: line.is === "failed" ? Theme.error : line.is === "now" ? Theme.accentText : Theme.textFaint
                }
                Label {
                    anchors { left: parent.left; leftMargin: Theme.icon + Theme.space3; right: parent.right; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    textStyle: line.is === "now" ? "label" : "body"
                    color: line.is === "now" || line.is === "failed" ? Theme.text : line.is === "done" ? Theme.textMuted : Theme.textFaint
                    text: line.modelData.title
                }
                Accessible.role: Accessible.StaticText
                Accessible.name: line.modelData.title + ", " + ({ done: "done", now: "now", failed: "did not work", skipped: "not needed", ahead: "to come" })[line.is]
            }
        }
    }

    Column {
        id: far
        readonly property var step: Words.step(root.state)
        readonly property real share: Words.share(root.state)
        visible: root.job.running && !!step && step.step === "build"
        width: parent.width
        spacing: Theme.space2
        ProgressBar { width: parent.width; indeterminate: far.share < 0; value: Math.max(0, far.share); Accessible.name: "Progress" }
        Item {
            width: parent.width
            height: figures.height
            Row {
                id: figures
                spacing: Theme.space5
                Repeater {
                    model: Words.figures(root.state)
                    Label { required property string modelData; textStyle: "caption"; color: Theme.textMuted; text: modelData }
                }
            }
            Label {
                readonly property var names: root.state && root.state.progress ? root.state.progress.running || [] : []
                anchors { left: figures.right; leftMargin: Theme.space5; right: parent.right }
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
                textStyle: "caption"
                color: Theme.textFaint
                text: names.length > 0 ? names[0] : ""
            }
        }
    }

    Label {
        visible: root.job.running
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.textMuted
        text: "Running for " + Words.span(root.state ? root.now - root.state.started : 0) + ". It goes on when you close this window, and a notification says when it is done."
    }

    Row {
        // Alone, the symbol of the log stands under the marks of the steps
        x: stop.visible ? 0 : -log.leftPadding
        spacing: Theme.space2
        Button {
            id: stop
            visible: Words.stoppable(root.state)
            text: "Stop"
            onClicked: root.job.stop()
        }
        Button {
            id: log
            visible: root.state !== null
            variant: "quiet"
            iconName: "scroll-text"
            text: root.log ? "Hide the log" : "Show the log"
            onClicked: root.log = !root.log
        }
    }
    StrixAppUpdateLog { visible: root.log; width: parent.width; events: root.job.events }
}
