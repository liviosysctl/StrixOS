// The owl of the distro, StrixMark of StrixUI, where it watches over something: the login, the lock
// screen, a question that needs an answer. What it does is its `mood`:
//   watch    awake: the logo as it stands
//   asleep   its lids are down, when nobody has been there for a while
//   awake    wide open, when somebody signed in or something needs an answer
// blink() closes both eyes for a moment, and with `blinks` it does so by itself now and then. While
// somebody is `typing` a password it shuts one eye, and with `bad` its beak turns red: a wrong one.
// With reduced motion its moods are not seen. It stands on a picture as text does, in the colour of
// the text.
//   Owl { width: 148; mood: root.idle ? "asleep" : "watch"; blinks: true; bad: root.error !== "" }
import QtQuick
import Strix

StrixMark {
    id: root

    property string mood: "watch"
    property bool blinks: false
    property bool typing: false

    /// The mood that is seen
    readonly property string shows: Theme.reducedMotion ? "watch" : root.mood
    /// The lids as the mood has them, and how far a blink has closed them
    property real lids: root.shows === "asleep" ? 0 : 1
    property real shut: 0

    ink: Theme.text
    sign: root.typing && root.shows === "watch" ? "login" : ""
    quiet: true
    open: root.lids * (1 - root.shut)
    wide: root.shows === "awake" ? 1 : 0

    // It falls asleep slowly and is awake at once
    Behavior on lids { NumberAnimation { duration: root.shows === "asleep" ? Theme.durReveal : Theme.durSlow; easing.type: Easing.InOutQuad } }
    Behavior on wide { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    function blink() {
        if (root.shows === "watch" && root.sign === "") closing.restart()
    }

    SequentialAnimation {
        id: closing
        NumberAnimation { target: root; property: "shut"; to: 1; duration: Theme.durInstant; easing.type: Easing.InQuad }
        PauseAnimation { duration: Theme.durInstant / 2 }
        NumberAnimation { target: root; property: "shut"; to: 0; duration: Theme.durInstant * 1.5; easing.type: Easing.OutQuad }
    }

    // The first blink once everything around it has arrived, then every 6 to 12 seconds
    Timer {
        repeat: true
        running: root.blinks && root.visible && root.shows === "watch"
        onRunningChanged: if (running) interval = Theme.durReveal + 400
        onTriggered: {
            root.blink()
            interval = 6000 + Math.random() * 6000
        }
    }
}
