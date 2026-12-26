// A job of the machine as it goes (StrixAppUpdateJob): its steps on one line under a moon that fills, how
// far the download and the build are, and on demand its log. For the page of the update and for that of an app.
import QtQuick
import Strix
import "StrixAppUpdateWords.js" as Words

Column {
    id: root

    required property var job
    readonly property var state: job.state
    property bool log: false

    width: parent ? parent.width : 0
    spacing: Theme.space4

    /// Counts the time while it runs
    property real now: Date.now() / 1000
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.visible && root.job.running; onTriggered: root.now = Date.now() / 1000 }

    // One check as on the Checks page of the app: the moon fills over all steps, each has its strokes
    CheckMoon {
        id: moon
        readonly property var course: Words.course(root.state)
        readonly property var names: root.state && root.state.progress ? root.state.progress.running || [] : []
        visible: course.names.length > 0 && !root.job.starting
        width: parent.width
        name: course.title
        about: root.job.running ? Words.figures(root.state).concat(names.length > 0 ? ["now " + names[0]] : []).join(", ") : ""
        status: course.status
        progress: course.share
        word: course.word
        steps: course.names
        // It moves for as long as the job does, also where no figure does
        WaitBars { visible: root.job.running; width: 22; height: 22; anchors.verticalCenter: parent.verticalCenter; Accessible.ignored: true }
        Item { visible: stop.visible; width: Theme.space2; height: 1 }
        Button { id: stop; visible: Words.stoppable(root.state); text: "Stop"; onClicked: root.job.stop() }
    }

    Label {
        visible: root.job.running
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.textMuted
        text: "Running for " + Words.span(root.state ? root.now - root.state.started : 0) + ". It goes on when you close this window, and a notification says when it is done."
    }

    Button {
        id: log
        visible: root.state !== null
        // Its words stand under those above
        x: -leftPadding
        variant: "quiet"
        iconName: "scroll-text"
        text: root.log ? "Hide the log" : "Show the log"
        onClicked: root.log = !root.log
    }
    StrixAppUpdateLog { visible: root.log; width: parent.width; events: root.job.events }
}
