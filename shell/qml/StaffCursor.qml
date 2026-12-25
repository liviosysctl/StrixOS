// The pointer of one of the staff (StaffCursors): its own face in the shape of a pointer, and beside
// it on a small plate what it does there. Who it is one sees, so the plate has no name; one
// without a drawing has a plain arrow and is named.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    required property string who
    /// { x, y, label, asks }, or null while it is nowhere
    property var one: null
    /// The part of the layout this screen shows
    required property rect area

    readonly property bool there: one !== null && one.x >= area.x && one.y >= area.y && one.x < area.x + area.width && one.y < area.y + area.height
    /// What it last did stays written while it goes
    property var last: null
    onOneChanged: {
        if (one === null) return
        // It appears where it is needed and travels only from there on
        glides = last !== null && opacity > 0
        last = one
        x = one.x - area.x
        y = one.y - area.y
    }
    property bool glides: false
    // The hand waits for this way before it presses (GLIDE in packages/assistant)
    readonly property int way: Theme.reducedMotion ? 1 : 420
    Behavior on x { enabled: root.glides; NumberAnimation { duration: root.way; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: root.glides; NumberAnimation { duration: root.way; easing.type: Easing.OutCubic } }

    visible: opacity > 0
    opacity: there ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }

    readonly property url drawing: Staff.pointer(who)
    readonly property bool drawn: drawing.toString() !== ""
    /// Where the plate begins, from the tip: beside the plain arrow, and behind a drawn one, whose
    /// two wings leave room between them
    readonly property size reach: drawn ? Qt.size(32, 36) : Qt.size(16, 22)

    Image {
        visible: root.drawn
        // The point it shows is its tip, a sixteenth into the drawing
        x: -width / 16
        y: -height / 16
        width: 56
        height: 56
        source: root.drawing
        smooth: true
        mipmap: true
    }
    Shape {
        visible: !root.drawn
        width: 16
        height: 22
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Theme.accent
            strokeColor: Theme.background
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M 0 0 L 0 18.5 L 4.6 14.4 L 7.6 21 L 10.7 19.6 L 7.8 13.2 L 14 12.8 Z" }
        }
    }

    Rectangle {
        id: plate
        // At the right and lower edge of the screen it stands on the other side of the pointer
        readonly property bool before: root.x + root.reach.width + width > root.area.width
        readonly property bool above: root.y + root.reach.height + height > root.area.height
        readonly property int gap: name.text !== "" && does.text !== "" ? Theme.space2 : 0
        x: before ? -width - Theme.space1 : root.reach.width
        y: above ? -height - Theme.space1 : root.reach.height
        visible: name.text !== "" || does.text !== ""
        width: name.width + gap + does.width + 2 * Theme.space2
        height: name.height + 2 * Theme.space1
        radius: Theme.radiusMd
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }

        Label {
            id: name
            x: Theme.space2
            y: Theme.space1
            textStyle: "label"
            text: {
                const asks = root.last !== null && root.last.asks
                return root.drawn ? (asks ? "Asks" : "") : Staff.name(root.who) + (asks ? " asks" : "")
            }
        }
        Label {
            id: does
            anchors { left: name.right; leftMargin: plate.gap; baseline: name.baseline }
            width: Math.min(implicitWidth, 360)
            elide: Text.ElideRight
            color: name.text === "" ? Theme.text : Theme.textMuted
            text: root.last ? root.last.label : ""
        }
    }
}
