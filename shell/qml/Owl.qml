// The mark of the distro in the colours of a theme: the lens, half moon and half night, with the
// owl that sleeps in the light and wakes in the night. What the owl does is its `mood`:
//   watch    one eye asleep, one open: the mark as it stands
//   asleep   both lids down, when nobody has been there for a while
//   awake    both eyes open, when somebody signed in or something needs an answer
// It goes to sleep and wakes over a half-closed frame; both eyes open at once, or over that frame
// when it slept. blink() closes the waking eye for a moment, and with `blinks` it does so by itself
// now and then.
// Nobody has to wait for it: a frame that is not there yet, or missing, is not shown and the one
// before it stays. With reduced motion the mark stands still in every mood.
// Up to 40 pixels it is the small form, which has only its open and its closed frame.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    property string dir: Quickshell.env("STRIX_LOGOS") || ""
    property string theme: Theme.current
    property string variant: Theme.variant
    property string mood: "watch"
    property bool blinks: false

    readonly property bool small: root.width <= 40
    /// The frame the mood asks for, and the one that is seen
    property string face: ""
    readonly property string wanted: Theme.reducedMotion ? "" : root.face
    property string shown: ""

    implicitWidth: 128
    implicitHeight: 128

    function blink() {
        if (root.mood === "watch" && !Theme.reducedMotion && !turning.running) closing.restart()
    }

    function turn(last, pause) {
        turning.last = last
        turning.pause = pause
        turning.restart()
    }

    onMoodChanged: {
        closing.stop()
        turning.stop()
        if (root.mood === "awake" && root.face === "-closed") root.turn("-awake", 160)
        else if (root.mood === "awake") root.face = "-awake"
        else if (root.mood === "asleep") root.turn("-closed", 160)
        else if (root.face === "-awake") root.face = ""
        else root.turn("", 200)
    }

    // As it comes it stands in its mood, without the way there
    Component.onCompleted: {
        turning.stop()
        root.face = root.mood === "asleep" ? "-closed" : root.mood === "awake" ? "-awake" : ""
    }

    Repeater {
        model: ["", "-half", "-closed", "-awake"]
        Drawing {
            required property string modelData
            readonly property bool due: root.wanted === modelData && status === Image.Ready
            onDueChanged: if (due) root.shown = modelData
            anchors.fill: parent
            piece: !root.small ? modelData : modelData === "-closed" ? "-small-closed" : "-small"
            dir: root.dir
            theme: root.theme
            variant: root.variant
            visible: root.shown === modelData
        }
    }

    // Falling asleep and waking
    SequentialAnimation {
        id: turning
        property string last
        property int pause
        PropertyAction { target: root; property: "face"; value: "-half" }
        PauseAnimation { duration: turning.pause }
        PropertyAction { target: root; property: "face"; value: turning.last }
    }

    SequentialAnimation {
        id: closing
        PropertyAction { target: root; property: "face"; value: "-half" }
        PauseAnimation { duration: Theme.durInstant / 2 }
        PropertyAction { target: root; property: "face"; value: "-closed" }
        PauseAnimation { duration: Theme.durInstant * 1.5 }
        PropertyAction { target: root; property: "face"; value: "-half" }
        PauseAnimation { duration: Theme.durInstant / 2 }
        PropertyAction { target: root; property: "face"; value: "" }
    }

    // The first blink once everything around it has arrived, then every 6 to 12 seconds
    Timer {
        repeat: true
        running: root.blinks && root.visible && root.mood === "watch" && !Theme.reducedMotion
        onRunningChanged: if (running) interval = Theme.durReveal + 400
        onTriggered: {
            root.blink()
            interval = 6000 + Math.random() * 6000
        }
    }
}
