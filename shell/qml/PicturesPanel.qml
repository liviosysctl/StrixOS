// The panel of the screenshot in the dock: the eight pictures taken last. Under the pointer, or
// with the keys on it, one shows what can be done with it; a click opens it, and it can be dragged
// into another window. Keys: the arrows, Enter opens, D draws, T reads the text, C copies, Delete.
import QtQuick
import Strix

Surface {
    id: root

    readonly property var all: Captures.pictures
    property int at: 0
    readonly property Item first: grid

    Component.onCompleted: Captures.loadPictures()

    elevation: "panel"
    stage: true
    implicitWidth: 2 * Theme.space4 + 4 * 164 + 3 * Theme.space2
    implicitHeight: grid.y + (all.length > 0 ? grid.height : none.height) + Theme.space4

    Label { x: Theme.space4; y: Theme.space4; height: take.height; verticalAlignment: Text.AlignVCenter; text: "Last pictures"; textStyle: "label" }
    Row {
        anchors { right: parent.right; rightMargin: Theme.space4 }
        y: Theme.space4
        spacing: Theme.space2
        Button { visible: root.all.length > 0; anchors.verticalCenter: parent.verticalCenter; variant: "quiet"; iconName: "folder"; text: "Folder"; onClicked: { Popups.close(); Captures.showFolder(root.all[0].path) } }
        // Between the brackets of a viewfinder
        Button { id: take; effect: "brackets"; text: "Take this screen"; onClicked: Captures.soon("screen") }
    }
    Contours {
        id: none
        visible: root.all.length === 0
        x: Theme.space4
        y: grid.y
        width: parent.width - 2 * x
        height: 200
        sign: "albums"
        title: "No pictures yet"
        text: "Screenshots you take stay here."
    }

    Grid {
        id: grid
        x: Theme.space4
        y: Theme.space4 + take.height + Theme.space3
        columns: 4
        spacing: Theme.space2
        activeFocusOnTab: true
        Keys.onPressed: event => {
            const step = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -columns, [Qt.Key_Down]: columns }[event.key]
            const file = root.all[root.at]
            if (step !== undefined) root.at = Math.max(0, Math.min(root.all.length - 1, root.at + step))
            else if (!file) return
            else if (event.key === Qt.Key_Delete) { Captures.trash(file.path); root.at = Math.max(0, Math.min(root.at, root.all.length - 1)) }
            else if (event.key === Qt.Key_C) Captures.copy(file.path)
            else {
                const run = { [Qt.Key_Return]: Captures.show, [Qt.Key_Enter]: Captures.show, [Qt.Key_D]: p => Captures.run("draw", p), [Qt.Key_T]: p => Captures.run("read", p) }[event.key]
                if (!run) return
                run(file.path)
                Popups.close()
            }
            event.accepted = true
        }
        Repeater {
            model: root.all
            // look: plate because a picture of any shape needs a ground to be seen on
            Rectangle {
                id: cell
                required property var modelData
                required property int index
                readonly property bool lit: here.hovered || grid.activeFocus && root.at === index
                width: 164
                height: 104
                radius: Theme.radiusMd
                color: Theme.surfaceSunken
                border { width: Theme.lineHair; color: lit ? Theme.borderStrong : Theme.border }

                Image {
                    anchors { fill: parent; margins: Theme.space1 }
                    source: "file://" + cell.modelData.path
                    sourceSize: Qt.size(2 * width, 2 * height)
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                }
                HoverHandler { id: here; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) root.at = cell.index }
                Item {
                    anchors.fill: parent
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(cell.modelData.path) })
                    Drag.active: carry.active
                    Accessible.role: Accessible.Button
                    Accessible.name: "Open the picture of " + Captures.when(cell.modelData.at)
                    Accessible.onPressAction: Captures.show(cell.modelData.path)
                    DragHandler { id: carry; target: null }
                    TapHandler { onTapped: { Captures.show(cell.modelData.path); Popups.close() } }
                }
                // What can be done with it, on a plate of its own so it is seen on any picture
                Rectangle {
                    visible: cell.lit
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: Theme.space1 }
                    width: acts.width
                    height: acts.height
                    radius: Theme.radiusMd
                    color: Theme.surface
                    border { width: Theme.lineHair; color: Theme.border }
                    MouseArea { anchors.fill: parent }
                    CaptureActions { id: acts; path: cell.modelData.path }
                }
                Rectangle {
                    visible: cell.lit
                    x: Theme.space1
                    y: Theme.space1
                    width: time.implicitWidth + 2 * Theme.space1
                    height: Theme.mark
                    radius: Theme.radiusSm
                    color: Theme.surface
                    Label { id: time; anchors.centerIn: parent; textStyle: "micro"; color: Theme.textMuted; text: Captures.when(cell.modelData.at) }
                }
                FocusRing { target: cell; anchors.margins: 0; visible: grid.activeFocus && root.at === cell.index }
            }
        }
    }
}
