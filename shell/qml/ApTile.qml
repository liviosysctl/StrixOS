// A note on the slide of Aperture (ApSheet): what it says (ApContent) stands on the slide as it
// is, with no plate and no head; its first words open its detail. It stands on its cells of the
// slide's grid (ApGrid.js): its upper left corner on a cross, its size in whole cells, and it
// glides from cell to cell when the layout changes. Arranging (at the foot of the slide) makes
// the notes movable: each shows the room it takes, the whole note is the handle, the corner at
// the lower right sets the size. Held, it goes from cell to cell under the pointer, always
// where it would land, while the others make room; nothing moves by accident outside arranging.
import QtQuick
import QtQuick.Shapes
import Aperture
import "ApGrid.js" as Grid

Item {
    id: tile

    required property var ap
    /// { id, kind, title, x, y, w, h, minW, minH, maxW, maxH, plate }
    required property var spec
    /// Its place now (the preview while something is dragged, else the layout), in cells
    required property var place
    /// The grid of the slide (ApGrid.geometry); the tile stands in a board that begins at its
    /// upper left corner
    required property var grid
    property bool editing: false
    /// What something that lies over its upper part leaves it: it moves down by this and shows less
    property real pushed: 0
    /// Its number, in reading order: for the caption and for Super Alt and a digit
    property int number: 0

    signal grabbed()
    /// Where it is dragged to, and the size it is dragged to, in pixels of the board
    signal dragged(real px, real py)
    signal sized(real pw, real ph)
    signal released()
    signal expand()
    signal remove()

    readonly property bool held: moveDrag.active || sizeDrag.active
    /// Where the leader to what it is about begins, in the note; `leads` says whether it has one
    readonly property point anchor: Qt.point(content.x + content.anchor.x, content.y + content.anchor.y)
    readonly property bool leads: content.anchor.x >= 0
    readonly property real ledge: content.ledge
    /// Its cells in pixels of the board
    readonly property var home: Grid.rect(grid, place.x, place.y, place.w, place.h)

    // Where it stood and how large it was when it was taken: the pointer moves from there
    property real startX: 0
    property real startY: 0
    property real startW: 0
    property real startH: 0
    x: home.x - grid.left
    y: home.y - grid.top + pushed
    width: home.width
    height: home.height - pushed
    z: held ? 10 : 0

    // From cell to cell: quick while it is held, a glide when the layout changes
    Behavior on x { NumberAnimation { duration: ApStyle.ms(tile.held ? 110 : 240); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: ApStyle.ms(tile.held ? 110 : 240); easing.type: Easing.OutCubic } }
    Behavior on width { NumberAnimation { duration: ApStyle.ms(tile.held ? 110 : 240); easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: ApStyle.ms(tile.held ? 110 : 240); easing.type: Easing.OutCubic } }

    // What it takes, while arranging: a dashed outline of its cells with a small square at each
    // corner to take it by, as a drawing marks what may be moved; solid and blue while it is
    // held. A note stands on the slide as it is: there is nothing behind its words
    Item {
        id: plate
        anchors.fill: parent
        opacity: tile.editing ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240); easing.type: Easing.OutCubic } }
        readonly property real pen: tile.held ? Math.max(1, Math.round(2 * ApStyle.u)) : ApStyle.line
        readonly property color ink: tile.held ? ApStyle.blue : ApStyle.alpha(ApStyle.rule, 0.55)
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.GeometryRenderer
            ShapePath {
                strokeColor: plate.ink
                strokeWidth: plate.pen
                fillColor: "transparent"
                strokeStyle: tile.held ? ShapePath.SolidLine : ShapePath.DashLine
                dashPattern: [6, 4]
                capStyle: ShapePath.FlatCap
                startX: plate.pen / 2; startY: plate.pen / 2
                PathLine { x: plate.width - plate.pen / 2; y: plate.pen / 2 }
                PathLine { x: plate.width - plate.pen / 2; y: plate.height - plate.pen / 2 }
                PathLine { x: plate.pen / 2; y: plate.height - plate.pen / 2 }
                PathLine { x: plate.pen / 2; y: plate.pen / 2 }
            }
        }
        Repeater {
            model: 4
            Rectangle {
                required property int index
                width: ApStyle.px(7)
                height: width
                x: (index % 2 === 0 ? 0 : plate.width) - width / 2
                y: (index < 2 ? 0 : plate.height) - height / 2
                color: tile.held ? ApStyle.blue : ApStyle.rule
            }
        }
    }

    // What it says stands 14 units inside its cells on every side
    ApContent {
        id: content
        readonly property real inset: ApStyle.px(14)
        x: inset
        y: inset
        width: parent.width - 2 * inset
        // This machine draws its parts as high as it may and as wide as that makes them, with
        // their figures to the left: on a narrow, high note (three columns of a screen of 16:10)
        // the figures would leave it, so its drawing is only as high as its width lets it be
        height: tile.spec.kind === "system" ? Math.min(parent.height - 2 * inset, ApStyle.px(60) + Math.max(0, width - ApStyle.px(225)) * 312 / 215) : parent.height - 2 * inset
        ap: tile.ap
        // Its size as it stands now: the content shows as much as that holds
        tile: Object.assign({}, tile.spec, { w: tile.place.w, h: tile.place.h })
        // Arranging is not using: the content takes no clicks then
        enabled: !tile.editing
        onExpand: tile.expand()
    }
    // Arranging: the word that takes it off the slide, outside its upper right corner, where it
    // covers none of its words; in the first row, where the bezel is, outside the lower one
    ApButton {
        z: 3
        opacity: tile.editing ? 1 : 0
        visible: opacity > 0
        // The word comes in over the last 80 ms of the outline
        Behavior on opacity { SequentialAnimation { PauseAnimation { duration: ApStyle.ms(tile.editing ? 160 : 0) } NumberAnimation { duration: ApStyle.ms(80) } } }
        x: parent.width - width + ApStyle.px(2)
        y: tile.place.y === 0 ? parent.height + ApStyle.px(1) : -height - ApStyle.px(1)
        size: 16
        text: "Remove"
        onClicked: tile.remove()
    }

    // Arranging: the figure is the handle
    DragHandler {
        id: moveDrag
        enabled: tile.editing
        target: null
        dragThreshold: 4
        onActiveChanged: {
            if (active) { tile.startX = tile.home.x - tile.grid.left; tile.startY = tile.home.y - tile.grid.top; tile.grabbed() }
            else tile.released()
        }
        onTranslationChanged: tile.dragged(tile.startX + translation.x, tile.startY + translation.y)
    }
    HoverHandler { enabled: tile.editing; cursorShape: moveDrag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }

    // The corner that sets the size
    Item {
        visible: tile.editing
        width: ApStyle.px(26)
        height: width
        anchors { right: parent.right; bottom: parent.bottom }
        HoverHandler { cursorShape: Qt.SizeFDiagCursor }
        DragHandler {
            id: sizeDrag
            target: null
            dragThreshold: 2
            onActiveChanged: {
                if (active) { tile.startW = tile.home.width; tile.startH = tile.home.height; tile.grabbed() }
                else tile.released()
            }
            onTranslationChanged: tile.sized(tile.startW + translation.x, tile.startH + translation.y)
        }
    }
}
