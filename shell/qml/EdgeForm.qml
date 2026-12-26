// The form of everything that grows out of an edge: the four pieces at the sides of the screen
// (EdgePiece) and the panels that hang from the upper one (Hang). It is the dark sheet of every plate
// (Surface in StrixUI), round towards the picture, runs out into the edge in a hollow curve, and lies
// in the light of the sky (edge.frag). How long it is and how far it reaches into the picture is the
// size of this item; the hollow curves lie outside of it, at both ends.
//   EdgeForm { side: Edges.Top; anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
//       width: 720; height: Theme.barHeight }
// Where Qt draws in software it is a plain sheet.
import QtQuick
import QtQuick.Window
import Quickshell
import Strix

Item {
    id: root

    /// The edge it grows out of: Edges.Top, Right, Bottom or Left
    property int side: Edges.Top
    /// Its corners towards the picture. The buttons stand a small step inside, theirs run parallel
    property real radius: Theme.radiusMd + (Theme.barHeight - Theme.control) / 2
    /// The hollow curve at its foot
    property real hollow: Theme.space4
    /// 0 to 1: how far its corner at the left or upper end, and at the other one, is taken back: a
    /// panel hangs there and goes on with its side
    property real squareStart: 0
    property real squareEnd: 0
    /// Its side goes on straight over the edge there, without the hollow
    property bool flushStart: false
    property bool flushEnd: false
    /// How far it goes on behind the edge, to cover the light of what it grows out of
    property real foot: 0
    /// How strong the light is that lies on it, and its dots; the edge has that of every plate
    property real lies: 1
    property real dust: 1
    /// Where its window stands on the screen: in the middle of the edge, without another word
    property point place: {
        const w = root.Window.window
        if (!w) return Qt.point(0, 0)
        const x = Screen.width - w.width, y = Screen.height - w.height
        return Qt.point(root.side === Edges.Left ? 0 : root.side === Edges.Right ? x : x / 2,
            root.side === Edges.Top ? 0 : root.side === Edges.Bottom ? y : y / 2)
    }

    readonly property bool upright: root.side === Edges.Left || root.side === Edges.Right

    Rectangle {
        visible: GraphicsInfo.api === GraphicsInfo.Software
        anchors.fill: parent
        color: Theme.surface
    }
    ShaderEffect {
        id: sheet
        visible: GraphicsInfo.api !== GraphicsInfo.Software && root.width > 0 && root.height > 0
        x: root.upright ? (root.side === Edges.Left ? -root.foot : 0) : -root.hollow
        y: root.upright ? -root.hollow : (root.side === Edges.Top ? -root.foot : 0)
        width: root.width + (root.upright ? root.foot : 2 * root.hollow)
        height: root.height + (root.upright ? 2 * root.hollow : root.foot)

        readonly property real corner: root.radius
        property real side: root.side === Edges.Top ? 0 : root.side === Edges.Right ? 1 : root.side === Edges.Bottom ? 2 : 3
        property size size: Qt.size(width, height)
        property size body: root.upright ? Qt.size(root.height, root.width) : Qt.size(root.width, root.height)
        property real middle: (root.upright ? height : width) / 2
        property real foot: root.foot
        property vector4d ends: Qt.vector4d(corner * (1 - root.squareStart), root.flushStart ? 0 : root.hollow,
            corner * (1 - root.squareEnd), root.flushEnd ? 0 : root.hollow)
        property color paint: Theme.smoke(Theme.surface)
        property color ink: Theme.light
        property real rim: Theme.lightPower
        property real pool: root.lies * Theme.lightPower
        property real dots: root.dust * Theme.lightPower
        // The light stands in the picture, which fills the screen
        property point from: Qt.point(0, 0)
        function aim() {
            const o = sheet.mapToItem(null, 0, 0)
            sheet.from = Qt.point(Theme.lightAt.x * Screen.width - root.place.x - o.x, Theme.lightAt.y * Screen.height - root.place.y - o.y)
        }
        // The dots come up around the pointer, as on every plate that answers it
        readonly property Item stage: Theme.stageOf(root)
        property point pointer: stage && near > 0 ? sheet.mapFromItem(stage, stage.pointer.x, stage.pointer.y) : Qt.point(-9999, -9999)
        property real near: stage && stage.pointer.over ? 1 : 0
        Behavior on near { NumberAnimation { duration: Theme.durSlow } }
        fragmentShader: Qt.resolvedUrl("edge.frag.qsb")

        readonly property var moved: [root.x, root.y, width, height, root.place, Theme.lightAt, visible]
        onMovedChanged: Qt.callLater(sheet.aim)
        Component.onCompleted: Qt.callLater(sheet.aim)
    }
}
