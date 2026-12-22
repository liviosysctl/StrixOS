// A group of settings: a heading, the rows on a plate of glass, and where it helps one line under it.
// Rows (SettingsRow) reach over the whole plate and part themselves by hair lines; the last draws none.
//   SettingsGroup { title: "Clock"; SettingsSwitch { title: "Time from the internet" } }
import QtQuick
import Strix

Column {
    id: root

    property string title
    /// One line under the plate
    property string note
    /// At the right of the heading: a button or a word
    property alias aside: aside.data
    default property alias rows: body.data

    width: parent ? parent.width : 480
    spacing: Theme.space2

    Item {
        width: parent.width
        height: Math.max(name.implicitHeight, aside.height)
        visible: root.title !== "" || aside.width > 0
        Label {
            id: name
            x: Theme.space1
            anchors.bottom: parent.bottom
            width: parent.width - aside.width - Theme.space3
            text: root.title
            textStyle: "heading"
            elide: Text.ElideRight
        }
        Row {
            id: aside
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Theme.space2
        }
    }

    Surface {
        width: parent.width
        elevation: "none"
        // The light of a row under the pointer runs parallel to the corners of the plate
        inset: Theme.space1
        height: body.height

        Column {
            id: body
            width: parent.width
            // The last row that shows draws no line under it
            onPositioningComplete: {
                let last = null
                for (const c of children) if (c.visible && c.height > 0) last = c
                for (const c of children) if (c.last !== undefined) c.last = c === last
            }
        }
    }

    Label {
        x: Theme.space1
        width: parent.width - 2 * Theme.space1
        visible: root.note !== ""
        text: root.note
        textStyle: "caption"
        color: Theme.textMuted
        wrapMode: Text.WordWrap
    }
}
