// The mark of the distro in the colours of a theme (packages/logo): the lens, half moon and half
// night, with the owl that sleeps in the light and wakes in the night. blink() closes the waking
// eye once, over a half-closed frame on the way down and up.
// Up to 40 pixels it is the small form, which has no half-closed frame.
// `dir` is the folder of the pictures (STRIX_LOGOS), one <theme>-<variant>.png each with -half,
// -closed, -small and -small-closed beside it.
import QtQuick
import Strix

Item {
    id: root

    property string dir
    property string theme: Theme.current
    property string variant: Theme.variant
    /// 0 open, 1 half closed, 2 closed
    property int lid: 0

    readonly property string base: "file://" + root.dir + "/" + root.theme + "-" + root.variant
    readonly property bool small: root.width <= 40

    implicitWidth: 128
    implicitHeight: 128

    function blink() {
        if (!Theme.reducedMotion) closing.restart()
    }

    Repeater {
        model: root.small ? ["-small", "-small", "-small-closed"] : ["", "-half", "-closed"]
        Image {
            required property string modelData
            required property int index
            anchors.fill: parent
            source: root.dir ? root.base + modelData + ".png" : ""
            sourceSize: Qt.size(root.width * 2, root.height * 2)
            smooth: true
            mipmap: true
            visible: root.lid === index
        }
    }

    SequentialAnimation {
        id: closing
        PropertyAction { target: root; property: "lid"; value: 1 }
        PauseAnimation { duration: 40 }
        PropertyAction { target: root; property: "lid"; value: 2 }
        PauseAnimation { duration: Theme.durInstant + 40 }
        PropertyAction { target: root; property: "lid"; value: 1 }
        PauseAnimation { duration: 40 }
        PropertyAction { target: root; property: "lid"; value: 0 }
    }
}
