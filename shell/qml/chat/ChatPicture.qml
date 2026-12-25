// A picture that went with a message, small; pressed it opens beside the talk.
import QtQuick
import QtQuick.Templates as T
import Quickshell.Widgets
import Strix

T.AbstractButton {
    id: root

    required property var store
    /// { id, name }
    required property var file
    property url source: ""

    implicitHeight: 132
    implicitWidth: picture.status === Image.Ready ? Math.min(260, Math.max(60, implicitHeight * picture.implicitWidth / Math.max(1, picture.implicitHeight))) : 176
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.name: root.file.name
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    ChatCall { id: line; store: root.store }
    Component.onCompleted: line.ask("file_get", { id: root.file.id }, r => root.source = r.path ? "file://" + r.path : "")

    background: Item { FocusRing { target: root } }
    contentItem: ClippingRectangle {
        radius: Theme.radiusMd
        color: Theme.surfaceSunken
        border { width: Theme.lineHair; color: root.hovered ? Theme.textMuted : Theme.border }
        Image { id: picture; anchors.fill: parent; source: root.source; sourceSize.height: 264; fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true }
        Label { visible: picture.status !== Image.Ready; anchors { fill: parent; margins: Theme.space2 } horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WrapAnywhere; textStyle: "caption"; color: Theme.textMuted; text: root.file.name }
    }
}
