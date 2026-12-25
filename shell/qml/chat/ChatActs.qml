// What can be done with one line of a list: seen while the pointer is on the line or the keys are in
// it. It stays in the row of Tab while it is not seen, and a line reached by Tab comes into sight.
import QtQuick

FocusScope {
    id: root

    property bool near: false
    readonly property bool shown: root.near || root.activeFocus
    default property alias acts: row.data
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    opacity: root.shown ? 1 : 0

    onActiveFocusChanged: {
        if (!root.activeFocus) return
        let view = root.parent
        while (view && !(view instanceof Flickable)) view = view.parent
        if (!view) return
        const y = root.mapToItem(view, 0, 0).y, air = 24
        if (y < air) view.contentY = Math.max(view.originY, view.contentY + y - air)
        else if (y + root.height > view.height - air) view.contentY = Math.min(view.originY + Math.max(0, view.contentHeight - view.height), view.contentY + y + root.height + air - view.height)
    }

    Row { id: row }
}
