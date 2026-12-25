// The pointer of one of the staff (StaffCursors): an arrow in its colour, and beside it on a small
// plate who it is and what it does there.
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

    Shape {
        width: 16
        height: 22
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Staff.colour(root.who)
            strokeColor: Theme.background
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M 0 0 L 0 18.5 L 4.6 14.4 L 7.6 21 L 10.7 19.6 L 7.8 13.2 L 14 12.8 Z" }
        }
    }

    Rectangle {
        id: plate
        // At the right and lower edge of the screen it stands on the other side of the arrow
        readonly property bool before: root.x + 16 + width > root.area.width
        readonly property bool above: root.y + 22 + height > root.area.height
        x: before ? -width - Theme.space1 : 16
        y: above ? -height - Theme.space1 : 22
        width: name.width + (does.text !== "" ? Theme.space2 + does.width : 0) + 2 * Theme.space2
        height: name.height + 2 * Theme.space1
        radius: Theme.radiusMd
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }

        Label {
            id: name
            x: Theme.space2
            y: Theme.space1
            textStyle: "label"
            text: Staff.name(root.who) + (root.last && root.last.asks ? " asks" : "")
        }
        Label {
            id: does
            anchors { left: name.right; leftMargin: Theme.space2; baseline: name.baseline }
            width: Math.min(implicitWidth, 360)
            elide: Text.ElideRight
            color: Theme.textMuted
            text: root.last ? root.last.label : ""
        }
    }
}
