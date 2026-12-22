// A picture that fills its place, cut to the corners of the plate. The next one comes in softly over
// the last, which stands until the new one is there; a picture is read no larger than it is shown.
import QtQuick
import QtQuick.Window
import Quickshell.Widgets
import Strix

Item {
    id: root

    property url source
    property real radius: Theme.radiusLg
    readonly property bool shown: old.status === Image.Ready || fresh.status === Image.Ready
    readonly property bool failed: fresh.status === Image.Error

    onSourceChanged: change()
    Component.onCompleted: change()
    function change() {
        if (String(source) === "") { arrive.stop(); fresh.opacity = 0; fresh.source = ""; old.source = ""; return }
        if (fresh.source === source) return
        if (fresh.status === Image.Ready) { arrive.stop(); old.source = fresh.source; fresh.opacity = 0 }
        fresh.source = source
        fresh.come()
    }
    // Not a Behavior: that one loses a value that comes back while its motion has just begun, as when
    // a picture is read again for another size
    NumberAnimation { id: arrive; target: fresh; property: "opacity"; to: 1; duration: Theme.durSlow; onFinished: old.source = "" }

    component Shot: Image {
        anchors.fill: parent
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        autoTransform: true
        // Steps of 256: a pull on the edge does not read the file again for every pixel
        sourceSize: { const s = Screen.devicePixelRatio, n = Math.ceil(Math.max(root.width, root.height) * s / 256) * 256; return Qt.size(n, n) }
    }
    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        Shot { id: old }
        Shot {
            id: fresh
            opacity: 0
            retainWhileLoading: true
            onStatusChanged: come()
            function come() { if (status === Image.Ready && opacity < 1) arrive.restart() }
        }
    }
    Rectangle { anchors.fill: parent; radius: root.radius; color: "transparent"; border.width: Theme.lineHair; border.color: Theme.glassEdge }
}
