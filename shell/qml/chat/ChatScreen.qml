// The screen of the one who works, as it is now, with its pointer. Livio only looks; the one button
// stops it.
import QtQuick
import Strix
import qs

Item {
    id: root
    required property var app
    readonly property var screen: app.store.screen

    Item {
        id: head
        x: Theme.space5
        width: parent.width - x - Theme.space3
        height: 56
        Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "heading"; text: Staff.name(root.screen.who) + "’s screen" }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.space2
            Button { variant: "danger"; iconName: "square"; text: "Stop" }
            IconButton { iconName: "x"; Accessible.name: "Close the screen" }
        }
    }
    Rectangle {
        id: glass
        anchors { left: parent.left; leftMargin: Theme.space5; right: parent.right; rightMargin: Theme.space5; top: head.bottom }
        height: width * 9 / 16
        color: Theme.surfaceSunken
        border { width: Theme.lineHair; color: Theme.borderStrong }
        Image { anchors { fill: parent; margins: 1 } source: root.screen.picture; fillMode: Image.PreserveAspectCrop; verticalAlignment: Image.AlignTop; smooth: true; mipmap: true }
        ApDart { x: parent.width * root.screen.x; y: parent.height * root.screen.y; tint: root.screen.tint }
    }
    Column {
        anchors { left: glass.left; right: glass.right; top: glass.bottom; topMargin: Theme.space4 }
        Repeater {
            model: root.screen.log
            Item {
                required property var modelData
                required property int index
                width: parent.width
                height: 24
                Label { id: at; anchors.verticalCenter: parent.verticalCenter; width: 48; textStyle: "caption"; color: Theme.textFaint; text: modelData.at }
                Label { anchors { left: at.right; right: parent.right; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; color: index === 0 ? Theme.text : Theme.textMuted; text: modelData.text }
            }
        }
    }
}
