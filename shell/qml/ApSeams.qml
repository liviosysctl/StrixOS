// The grid of Aperture's slide (ApSheet) as it is seen. While the slide is read nothing of it is
// drawn: nothing lies on the ground but what has a job. While the notes are arranged it shows as
// the seams of the white wall panels of a test chamber, a fine white line around every cell;
// what is held shows the corners of the cells it would land on, and what has landed lights its
// corners in blue for a moment.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: marks

    required property var sheet
    /// How far the board of the notes is scrolled, in whole rows
    property int scrolled: 0

    readonly property int columns: sheet.grid.columns
    readonly property int rows: sheet.grid.rows
    readonly property real arm: Math.max(4, Math.round(9 * sheet.u))
    readonly property real pen: Math.max(1, Math.round(sheet.u))
    /// 0 while the slide is read, 1 while it is arranged
    property real open: sheet.ap.editing ? 1 : 0
    Behavior on open {
        NumberAnimation {
            duration: ApStyle.ms(marks.sheet.ap.editing ? 320 : 240)
            easing.type: marks.sheet.ap.editing ? Easing.OutCubic : Easing.InCubic
        }
    }
    /// The four corners of a rectangle of the slide
    function bounds(r) {
        return [Qt.point(r.x, r.y), Qt.point(r.x + r.width, r.y), Qt.point(r.x, r.y + r.height), Qt.point(r.x + r.width, r.y + r.height)]
    }
    /// The corners of the cells of `rect` light up, `delay` ms from now
    function light(rect, delay) {
        marks.bounds(rect).forEach((p, i) => flare.createObject(marks, { x: p.x, y: p.y, sx: i % 2 === 0 ? 1 : -1, sy: i < 2 ? 1 : -1, delay: delay }))
    }

    // The panels: each cell with the seam around it; they come up from the middle of their cell
    // as the grid opens, row by row. There are none until then
    Repeater {
        model: marks.open > 0 ? marks.columns * marks.rows : 0
        Rectangle {
            required property int index
            readonly property var cell: marks.sheet.cells(index % marks.columns, Math.floor(index / marks.columns), 1, 1)
            readonly property real lag: Math.floor(index / marks.columns) * 0.06
            readonly property real p: Math.max(0, Math.min(1, (marks.open - lag) / (1 - 0.42)))
            visible: p > 0
            x: cell.x - marks.sheet.grid.gap / 2 + (1 - p) * marks.sheet.grid.pitchX * 0.04
            y: cell.y - marks.sheet.grid.gap / 2 + (1 - p) * marks.sheet.grid.pitchY * 0.04
            width: marks.sheet.grid.pitchX - (1 - p) * marks.sheet.grid.pitchX * 0.08
            height: marks.sheet.grid.pitchY - (1 - p) * marks.sheet.grid.pitchY * 0.08
            color: "transparent"
            border.width: marks.pen
            border.color: Qt.rgba(1, 1, 1, 0.35 * p)
        }
    }
    // A corner of a cell, as two short strokes
    component Corner: Item {
        property real across: marks.arm
        property real down: marks.arm
        property real sx: 1
        property real sy: 1
        property color color: ApStyle.blue
        readonly property real w: Math.max(1, Math.round(2 * marks.sheet.u))
        Rectangle { x: parent.sx > 0 ? 0 : -parent.across; y: parent.sy > 0 ? 0 : -parent.w; width: parent.across; height: parent.w; color: parent.color }
        Rectangle { x: parent.sx > 0 ? 0 : -parent.w; y: parent.sy > 0 ? 0 : -parent.down; width: parent.w; height: parent.down; color: parent.color }
    }
    // The cells of what is held: where it lands when it is let go
    Repeater {
        model: marks.sheet.ap.held !== "" && marks.sheet.ap.preview ? marks.bounds((() => {
            const t = marks.sheet.ap.preview.find(o => o.id === marks.sheet.ap.held)
            return t ? marks.sheet.cells(t.x, t.y - marks.scrolled, t.w, t.h) : Qt.rect(0, 0, 0, 0)
        })()) : []
        Corner {
            required property var modelData
            required property int index
            x: modelData.x
            y: modelData.y
            sx: index % 2 === 0 ? 1 : -1
            sy: index < 2 ? 1 : -1
            across: marks.arm * 1.6
            down: marks.arm * 1.6
            Behavior on x { NumberAnimation { duration: ApStyle.ms(110); easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: ApStyle.ms(110); easing.type: Easing.OutCubic } }
        }
    }
    // What has landed: its corners light and go out
    Component {
        id: flare
        Corner {
            id: one
            property int delay: 0
            property real t: 1
            across: marks.arm * (2.2 - 1.2 * t)
            down: marks.arm * (2.2 - 1.2 * t)
            color: ApStyle.alpha(ApStyle.blue, 1 - t)
            SequentialAnimation {
                running: true
                PauseAnimation { duration: ApStyle.ms(one.delay) }
                NumberAnimation { target: one; property: "t"; from: 0; to: 1; duration: ApStyle.ms(900); easing.type: Easing.OutCubic }
                ScriptAction { script: one.destroy() }
            }
        }
    }
}
