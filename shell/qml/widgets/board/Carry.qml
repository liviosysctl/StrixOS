// A press that is drawn out of the shelf carries the kind onto the desktop.
import QtQuick

DragHandler {
    id: root

    required property var shelf
    property string kind
    property var cells
    readonly property point there: shelf.board.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
    target: null
    cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    onActiveChanged: {
        if (active) shelf.board.carrier.take(kind, cells.w, cells.h, there)
        // One that was taken away ends the same way first, and only then says so
        else Qt.callLater(() => { if (shelf.carrying) shelf.board.carrier.release(true) })
    }
    onThereChanged: if (active && shelf.carrying) shelf.board.carrier.move(there)
    onCanceled: if (shelf.carrying) shelf.board.carrier.release(false)
}
