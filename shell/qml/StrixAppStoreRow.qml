// An app in the list of the store: its picture, its name, what it is, and at the right how it
// stands or the way to install it. A press on the row opens its page.
import QtQuick
import Strix
import "StrixAppUpdateWords.js" as Words

Item {
    id: root

    required property var app
    /// The list says already that these are the installed ones
    property bool installed: false
    readonly property bool at: StrixAppStoreShelf.at === app.attr
    /// By the keyboard, or by the pointer
    signal opened(bool keys)

    height: 62

    Rectangle {
        anchors.fill: parent
        color: over.hovered ? Theme.rowOver : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
    }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.opened(false) }

    Rectangle { anchors.bottom: parent.bottom; x: Theme.space3; width: parent.width - 2 * x; height: Theme.lineHair; color: Theme.border }
    StrixAppStoreIcon { id: icon; size: 34; x: Theme.space3; anchors.verticalCenter: parent.verticalCenter; app: root.app }
    // Wide enough: the name in a column of its own and what it is beside it; else under one another
    readonly property bool flat: width > 760
    Label {
        id: name
        anchors { left: icon.right; leftMargin: Theme.space4; verticalCenter: parent.verticalCenter; verticalCenterOffset: root.flat || about.text === "" ? 0 : -11 }
        width: root.flat ? Math.round(root.width * 0.24) : side.x - x - Theme.space4
        elide: Text.ElideRight
        textStyle: "label"
        font.pixelSize: Theme.styles.label.pixelSize + 1
        text: StrixAppStoreShelf.title(root.app)
    }
    Label {
        id: about
        anchors { left: root.flat ? name.right : name.left; leftMargin: root.flat ? Theme.space4 : 0; right: side.left; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter; verticalCenterOffset: root.flat ? 0 : 12 }
        elide: Text.ElideRight
        textStyle: root.flat ? "body" : "caption"
        color: Theme.textMuted
        text: root.app.text
    }
    StrixAppFocus { name: StrixAppStoreShelf.title(root.app) + ", " + root.app.text; onPressed: root.opened(true) }

    Item {
        id: side
        z: 6
        anchors { right: parent.right; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
        width: root.at ? 120 : button.visible ? button.width : state.visible ? state.implicitWidth : 0
        height: Theme.control
        Column {
            visible: root.at
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.space1
            Row {
                anchors.right: parent.right
                spacing: Theme.space2
                WaitCells { visible: !far.visible; width: Theme.icon; anchors.verticalCenter: parent.verticalCenter; Accessible.ignored: true }
                Label { textStyle: "caption"; color: Theme.textMuted; text: StrixAppStoreShelf.job.starting ? "Starting" : Words.brief(StrixAppStoreShelf.job.state) }
            }
            // How far it is, once that is known
            Ruler {
                id: far
                readonly property real share: Words.share(StrixAppStoreShelf.job.state)
                visible: root.at && !StrixAppStoreShelf.job.starting && share >= 0 && share < 1
                width: parent.width
                height: Theme.space2
                still: 1
                high: share
            }
        }
        Label {
            id: state
            visible: !root.at && text !== ""
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            textStyle: "caption"
            color: Theme.textMuted
            text: root.installed ? "" : root.app.state === "system" ? "Comes with Strix" : root.app.state === "installed" ? "Installed" : ""
        }
        // The keyboard goes from row to row; the page of the app has the same button
        Button {
            id: button
            visible: !root.at && root.app.state === ""
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            focusPolicy: Qt.NoFocus
            text: "Install"
            enabled: StrixAppStoreShelf.held === ""
            Accessible.name: "Install " + root.app.name
            onClicked: StrixAppStoreShelf.install(root.app.attr)
        }
    }
}
