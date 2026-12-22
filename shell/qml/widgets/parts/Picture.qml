// A picture that fills its place, cut to the corners of the plate. The next one comes in softly over
// the last, which stands until the new one is there; a picture is read no larger than it is shown.
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Strix

Item {
    id: root

    property url source
    property real radius: Theme.radiusLg
    readonly property bool shown: old.status === Image.Ready || fresh.status === Image.Ready
    readonly property bool failed: fresh.status === Image.Error

    /// The layers stay as long as there is a picture at all: one that goes while it is drawn is missed
    readonly property bool used: String(source) !== "" || shown

    onSourceChanged: change()
    Component.onCompleted: change()
    function change() {
        if (String(source) === "") { fresh.source = ""; old.source = ""; return }
        if (fresh.status === Image.Ready) old.source = fresh.source
        fresh.source = source
    }

    component Shot: Image {
        anchors.fill: parent
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        autoTransform: true
        // Its own size once it stands: a pull on the edge does not read the file for every step
        sourceSize: Qt.size(0, 0)
    }
    Item {
        id: both
        anchors.fill: parent
        visible: false
        layer.enabled: root.used
        layer.smooth: true
        Shot { id: old; sourceSize: fresh.sourceSize }
        Shot {
            id: fresh
            sourceSize: { const s = Screen.devicePixelRatio, n = Math.ceil(Math.max(root.width, root.height) * s / 256) * 256; return Qt.size(n, n) }
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durSlow } }
            onOpacityChanged: if (opacity === 1) old.source = ""
        }
    }
    Rectangle { id: mask; anchors.fill: parent; radius: root.radius; visible: false; layer.enabled: root.used }
    MultiEffect {
        anchors.fill: parent
        visible: root.shown
        source: both
        autoPaddingEnabled: false
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
    }
    Rectangle { anchors.fill: parent; radius: root.radius; color: "transparent"; border.width: Theme.lineHair; border.color: Theme.glassEdge }
}
