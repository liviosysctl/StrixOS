// The form of everything that grows out of an edge: the frame in the middle of the four sides of the
// screen (Frame), the bar where it is deeper (Bar), what comes out of it for a while (EdgePiece) and the
// panels that hang from the bar (Hang). It is the dark sheet of every plate (Surface in StrixUI), bends
// away from the picture at both ends, runs out into the edge in a hollow curve, and lies in the light of
// the sky (edge.frag). How long it is and how far it reaches into the picture is the size of this item;
// the curves go on outside of it, at both ends.
//   EdgeForm { side: Edges.Top; anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
//       width: 720; height: Theme.barHeight }
//   EdgeForm { side: Edges.Left; runs: 200; width: frame; height: 900 }
// Where Qt draws in software it is a plain sheet.
import QtQuick
import QtQuick.Window
import Quickshell
import Strix

Item {
    id: root

    /// The edge it grows out of: Edges.Top, Right, Bottom or Left
    property int side: Edges.Top
    /// How deep the frame at the sides of the screen is
    readonly property real frame: Theme.space2
    /// The length of the one long curve in which it runs out into the edge, half of it outside of this
    /// item. 0: a round corner and a small hollow curve
    property real runs: 0
    /// The two bends of the long curve, of one size: so large that they have met when it has run out
    readonly property real bend: root.runs > 0 && root.deep > 0 ? (root.runs * root.runs / root.deep + root.deep) / 4 : 0
    /// Its corners towards the picture. The buttons stand a small step inside, theirs run parallel
    property real radius: root.runs > 0 ? root.bend : Theme.radiusMd + (Theme.barHeight - Theme.control) / 2
    /// The hollow curve at its foot
    property real hollow: root.runs > 0 ? root.bend : Theme.space4
    /// How far the curves reach over its ends
    readonly property real over: root.runs > 0 ? Math.ceil(root.runs / 2) : root.hollow
    /// How far it goes on behind the edge, to cover the light of what it grows out of
    property real foot: 0
    /// How strong the light is that lies on it, and its dots; the edge has that of every plate
    property real lies: 0.35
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
    readonly property real deep: root.upright ? root.width : root.height

    Rectangle {
        visible: GraphicsInfo.api === GraphicsInfo.Software
        anchors.fill: parent
        color: Theme.surface
    }
    ShaderEffect {
        id: sheet
        visible: GraphicsInfo.api !== GraphicsInfo.Software && root.width > 0 && root.height > 0
        x: root.upright ? (root.side === Edges.Left ? -root.foot : 0) : -root.over
        y: root.upright ? -root.over : (root.side === Edges.Top ? -root.foot : 0)
        width: root.width + (root.upright ? root.foot : 2 * root.over)
        height: root.height + (root.upright ? 2 * root.over : root.foot)

        property real side: root.side === Edges.Top ? 0 : root.side === Edges.Right ? 1 : root.side === Edges.Bottom ? 2 : 3
        property size size: Qt.size(width, height)
        property size body: root.upright ? Qt.size(root.height, root.width) : Qt.size(root.width, root.height)
        property size bends: Qt.size(root.radius, root.hollow)
        property real foot: root.foot
        property color paint: Theme.smoke(Theme.surface)
        property color ink: Theme.light
        property color spark: Theme.accentText
        property real rim: Theme.lightPower
        property real pool: root.lies * Theme.lightPower
        property real dots: root.dust * Theme.lightPower
        // The light stands in the picture, which fills the screen
        property point from: Qt.point(0, 0)
        function aim() {
            const o = sheet.mapToItem(null, 0, 0)
            sheet.from = Qt.point(Theme.lightAt.x * Screen.width - root.place.x - o.x, Theme.lightAt.y * Screen.height - root.place.y - o.y)
        }
        // The dots, as on every plate (Lit). The frame has none
        property point pointer: motes.item ? motes.item.pointer : Qt.point(-9999, -9999)
        property point tail: motes.item ? motes.item.tail : pointer
        property vector4d wave: motes.item ? motes.item.wave : Qt.vector4d(0, 0, 0, 0)
        property real near: motes.item ? motes.item.near : 0
        property real stir: motes.item ? motes.item.stir : 0
        property real time: motes.item ? motes.item.time : 0
        Loader { id: motes; active: root.dust > 0; sourceComponent: Dust { plate: sheet; from: sheet.from } }
        fragmentShader: Qt.resolvedUrl("edge.frag.qsb")

        readonly property var moved: [root.x, root.y, width, height, root.place, Theme.lightAt, visible]
        onMovedChanged: Qt.callLater(sheet.aim)
        Component.onCompleted: Qt.callLater(sheet.aim)
    }
}
