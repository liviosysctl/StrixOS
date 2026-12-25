// The staff as a grid of faces, four in a row. The arrows walk over them; Enter and Space choose.
//   ChatFaces { staff: store.staff; chosen: ["glados"]; onChose: id => … }
import QtQuick
import Strix

Grid {
    id: root

    property var staff: []
    property var chosen: []
    /// Only who they are, without what they do right now: where one chooses among them
    property bool plain: false
    /// What stands after the last face
    default property alias more: tail.data
    signal chose(string id)
    /// Down from the last row
    signal past()

    columns: 4
    rowSpacing: Theme.space1
    columnSpacing: (width - columns * 56) / (columns - 1)

    function face(id) { const one = root.staff.find(s => s.id === id) || { id: id, name: id }; return root.plain ? { id: id, name: one.name } : one }
    Repeater {
        id: faces
        model: root.staff.map(s => s.id)
        ChatFace {
            required property string modelData
            one: root.face(modelData)
            chosen: root.chosen.indexOf(modelData) >= 0
            onClicked: root.chose(modelData)
        }
    }
    Item { id: tail; visible: children.length > 0; width: 56; height: 62 }

    function take(i) {
        const item = i < faces.count ? faces.itemAt(i) : tail.children[0]
        if (item) item.forceActiveFocus(Qt.TabFocusReason)
    }
    readonly property int stops: faces.count + (tail.visible ? 1 : 0)
    function at() { for (let i = 0; i < faces.count; i++) if (faces.itemAt(i) && faces.itemAt(i).activeFocus) return i; return faces.count }
    Keys.onPressed: event => {
        const by = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -4, [Qt.Key_Down]: 4 }[event.key]
        if (by === undefined || event.modifiers !== Qt.NoModifier && event.modifiers !== Qt.KeypadModifier) return
        const to = root.at() + by
        if (to >= 0 && to < root.stops) root.take(to)
        else if (by === 4 && Math.floor(root.at() / 4) < Math.floor((root.stops - 1) / 4)) root.take(root.stops - 1)
        else if (by === 4) root.past()
        else if (by === -4) return
        event.accepted = true
    }
}
