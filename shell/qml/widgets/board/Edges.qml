// The edges and corners of a widget on the board, which size it: the one under the pointer lights up.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    required property var slot

    // The lit edge: the middle of a side as a short stroke, a corner as its curve, in the light
    Shape {
        id: rim
        anchors.fill: parent
        opacity: root.slot.lit ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        preferredRendererType: Shape.CurveRenderer
        readonly property string path: {
            const W = root.slot.width, H = root.slot.height, i = 1, k = root.slot.corner - i, tail = Math.min(18, W / 4, H / 4)
            const ex = root.slot.litX, ey = root.slot.litY
            const cx = ex < 0 ? i : W - i, cy = ey < 0 ? i : H - i
            if (ex !== 0 && ey !== 0)
                return "M " + (cx - ex * (k + tail)) + " " + cy + " L " + (cx - ex * k) + " " + cy
                    + " A " + k + " " + k + " 0 0 " + (ex * ey > 0 ? 0 : 1) + " " + cx + " " + (cy - ey * k)
                    + " L " + cx + " " + (cy - ey * (k + tail))
            const long = Math.min(64, (ex !== 0 ? H : W) * 0.4)
            if (ex !== 0) return "M " + cx + " " + (H - long) / 2 + " L " + cx + " " + (H + long) / 2
            if (ey !== 0) return "M " + (W - long) / 2 + " " + cy + " L " + (W + long) / 2 + " " + cy
            return ""
        }
        ShapePath {
            strokeColor: Theme.accentText
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"
            PathSvg { path: rim.path }
        }
    }

    // The handles: a strip along each side and a square on each corner, reaching half the gap out, so
    // neighbours never share one
    Repeater {
        model: [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, -1], [-1, 1], [1, 1]]
        Item {
            id: edge
            required property var modelData
            readonly property int ex: modelData[0]
            readonly property int ey: modelData[1]
            readonly property real out: Theme.space2 / 2
            readonly property real inside: 6
            readonly property real square: Theme.radiusLg + 2
            readonly property bool isCorner: ex !== 0 && ey !== 0
            readonly property int cursor: isCorner ? (ex === ey ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor) : ex !== 0 ? Qt.SizeHorCursor : Qt.SizeVerCursor
            z: isCorner ? 4 : 3
            x: ex < 0 ? -out : ex > 0 ? root.slot.width - (isCorner ? square - out : inside) : square - out
            y: ey < 0 ? -out : ey > 0 ? root.slot.height - (isCorner ? square - out : inside) : square - out
            width: isCorner ? square : ex !== 0 ? out + inside : root.slot.width - 2 * (square - out)
            height: isCorner ? square : ey !== 0 ? out + inside : root.slot.height - 2 * (square - out)

            HoverHandler { id: hover; cursorShape: edge.cursor; onHoveredChanged: root.slot.light(edge.ex, edge.ey, hovered) }
            DragHandler {
                target: null
                cursorShape: edge.cursor
                onActiveChanged: {
                    if (active) {
                        root.slot.start = { x: root.slot.x, y: root.slot.y, w: root.slot.width, h: root.slot.height }
                        root.slot.held = true
                        root.slot.board.touched(root.slot.wid)
                        root.slot.light(edge.ex, edge.ey, true)
                        return
                    }
                    if (root.slot.landing) root.slot.board.places.put(root.slot.wid, root.slot.landing[0], root.slot.landing[1], root.slot.landing[2], root.slot.landing[3])
                    root.slot.landing = null
                    root.slot.rest()
                    root.slot.light(edge.ex, edge.ey, hover.hovered)
                }
                onActiveTranslationChanged: if (active) root.slot.pull(edge.ex, edge.ey, activeTranslation.x, activeTranslation.y)
            }
        }
    }
}
