// The left side: the search over every talk, the staff by their faces, the projects, the talks.
// A face shows the talks with that one; the talks that are pinned stand first.
import QtQuick
import Strix
import qs

Surface {
    id: root

    required property var app
    readonly property var store: app.store
    elevation: "none"
    inset: Theme.space2

    component Head: Label {
        x: Theme.space2
        textStyle: "caption"
        color: Theme.textFaint
        height: 28
        verticalAlignment: Text.AlignBottom
        bottomPadding: Theme.space1
    }
    component Line: ListRow {
        id: line
        property string who: ""
        width: parent ? parent.width : 0
        leftPadding: line.who !== "" ? 32 : Theme.space2
        StaffMark { visible: line.who !== ""; who: line.who || "glados"; size: Theme.icon; x: Theme.space2; anchors.verticalCenter: parent.verticalCenter }
    }

    Item {
        id: top
        x: root.inset
        y: root.inset
        width: parent.width - 2 * x
        height: Theme.control
        SearchField { id: find; width: parent.width - fresh.width - Theme.space1; placeholderText: "Search all chats" }
        IconButton { id: fresh; anchors.right: parent.right; iconName: "pencil"; Accessible.name: "New chat"; ToolTip { text: "New chat, Ctrl N"; visible: fresh.hovered } }
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: parent.bottom; margins: root.inset }
        contentHeight: all.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: all
            width: parent.width

            Grid {
                topPadding: Theme.space1
                columns: 4
                rowSpacing: Theme.space1
                columnSpacing: (all.width - 4 * 56) / 3
                Repeater {
                    model: root.store.staff
                    ChatFace { required property var modelData; one: modelData; chosen: root.app.view !== "project" && root.store.who.indexOf(modelData.id) >= 0 }
                }
                // The twelfth place: several of them in one chat
                T12 {}
            }

            Head { text: "Projects" }
            Repeater {
                model: root.store.projects
                Line { required property var modelData; text: modelData.name; iconName: "folder"; selected: root.app.view === "project" && modelData.id === root.store.project.id }
            }

            Head { text: "Chats" }
            Repeater {
                model: root.store.talks
                Line {
                    required property var modelData
                    who: modelData.who
                    text: modelData.title
                    detail: modelData.when
                    selected: root.app.view === "talk" && modelData.id === root.store.talk
                }
            }
        }
    }

    component T12: Item {
        width: 56
        height: 62
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        Rectangle {
            id: ring
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            width: 38
            height: 38
            radius: Theme.radiusSm
            color: over.hovered ? Theme.surfaceRaised : "transparent"
            border { width: Theme.lineHair; color: Theme.borderStrong }
            Icon { anchors.centerIn: parent; name: "plus"; hovered: over.hovered }
        }
        Label { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } textStyle: "micro"; color: Theme.textMuted; text: "Several" }
    }
}
