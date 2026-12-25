// What a message of the tools for the screen has under its words (Notifications): the picture that
// was taken, which can also be dragged into another window, and what can be done with it; a button
// for an address that was read; the colour that was picked. strix-capture names them in the hints of
// the message: x-strix-file, x-strix-link, x-strix-colour.
import QtQuick
import Strix

Item {
    id: root

    /// The message
    required property var note
    /// Only the shell's own tools have a word in this
    readonly property var hints: Notifs.own(note) && note.appName === "Capture" ? note.hints : ({})
    readonly property string file: root.hints["x-strix-file"] || ""
    readonly property string link: root.hints["x-strix-link"] || ""
    readonly property string colour: root.hints["x-strix-colour"] || ""
    readonly property bool picture: file !== "" && !file.endsWith(".mp4")
    readonly property bool wanted: file !== "" || link !== "" || colour !== ""
    /// How tall the picture may be
    property int most: 180
    /// Something was done with it: the message may go
    signal done()

    visible: wanted
    height: wanted ? column.implicitHeight : 0

    Column {
        id: column
        width: parent.width
        spacing: Theme.space2

        // Drawn as large as it is, up to the width of the message
        Rectangle {
            id: frame
            visible: root.picture && shot.status === Image.Ready
            width: parent.width
            height: visible ? Math.min(root.most, Math.max(48, Math.min(shot.implicitHeight, shot.implicitHeight * width / Math.max(1, shot.implicitWidth)))) : 0
            radius: Theme.radiusMd
            color: Theme.surfaceSunken
            border { width: Theme.lineHair; color: drag.hovered ? Theme.borderStrong : Theme.border }
            Image {
                id: shot
                anchors { fill: parent; margins: Theme.lineHair }
                source: root.picture ? "file://" + root.file : ""
                sourceSize.width: 640
                asynchronous: true
                fillMode: implicitWidth <= width && implicitHeight <= height ? Image.Pad : Image.PreserveAspectFit
            }
            HoverHandler { id: drag; cursorShape: Qt.PointingHandCursor }
            Item {
                id: carried
                anchors.fill: parent
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
                Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(root.file) })
                Drag.imageSource: root.picture ? "file://" + root.file : ""
                Drag.imageSourceSize: Qt.size(160, 0)
                Drag.active: carry.active
                DragHandler { id: carry; target: null }
                TapHandler { onTapped: carried.show() }
                function show() { Captures.show(root.file); root.done() }
                Accessible.role: Accessible.Button
                Accessible.name: "Show in Files"
                Accessible.onPressAction: carried.show()
            }
        }
        Row {
            visible: root.colour !== ""
            spacing: Theme.space2
            Rectangle {
                width: Theme.space6 * 2
                height: Theme.control
                radius: Theme.radiusMd
                color: root.colour || "transparent"
                border { width: Theme.lineHair; color: Theme.borderStrong }
            }
        }
        Button { visible: root.link !== ""; iconName: "arrow-up-right"; text: "Open"; onClicked: { Captures.show(root.link); root.done() } }
        CaptureActions { visible: root.file !== ""; path: root.file; onDone: root.done() }
    }
}
