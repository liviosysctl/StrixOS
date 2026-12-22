// A kind of widget to be looked at, at its own size or scaled into the room it is given: the widget
// itself with what it shows right now (or, where it has nothing yet, with an example), not a picture
// of it. Nothing in it answers.
import QtQuick
import Strix
import qs.widgets

Item {
    id: root

    property string type
    property int w: 4
    property int h: 2
    property bool live: true

    readonly property var kind: Kinds.of(type)
    readonly property real fullWidth: w * (Theme.gridCell + Theme.space2) - Theme.space2
    readonly property real fullHeight: h * (Theme.gridCell + Theme.space2) - Theme.space2
    readonly property real fit: Math.min(1, width / fullWidth, height / fullHeight)
    /// What stands there, after scaling
    readonly property real shownWidth: fullWidth * fit
    readonly property real shownHeight: fullHeight * fit

    enabled: false

    Loader {
        id: loader
        anchors.centerIn: parent
        width: root.fullWidth
        height: root.fullHeight
        scale: root.fit
        asynchronous: true
        active: root.type !== "" && root.kind !== null
        source: root.kind ? Kinds.url(root.kind) : ""
        opacity: status === Loader.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        onLoaded: {
            item.preview = true
            item.cols = Qt.binding(() => root.w)
            item.rows = Qt.binding(() => root.h)
            item.live = Qt.binding(() => root.live)
        }
    }
}
