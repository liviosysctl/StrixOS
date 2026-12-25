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

    height: 52

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMd
        color: over.hovered ? Theme.surfaceRaised : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
    }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.opened(false) }

    StrixAppStoreIcon { id: icon; x: Theme.space3; anchors.verticalCenter: parent.verticalCenter; app: root.app }
    Column {
        anchors { left: icon.right; leftMargin: Theme.space4; right: side.left; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter }
        Label { width: parent.width; elide: Text.ElideRight; textStyle: "label"; text: StrixAppStoreShelf.title(root.app) }
        Label { visible: text !== ""; width: parent.width; elide: Text.ElideRight; textStyle: "caption"; color: Theme.textMuted; text: root.app.text }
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
            Label { width: parent.width; horizontalAlignment: Text.AlignRight; textStyle: "caption"; color: Theme.textMuted; text: StrixAppStoreShelf.job.starting ? "Starting" : Words.brief(StrixAppStoreShelf.job.state) }
            ProgressBar {
                readonly property real share: Words.share(StrixAppStoreShelf.job.state)
                width: parent.width
                indeterminate: StrixAppStoreShelf.job.starting || share < 0 || share >= 1
                value: Math.max(0, share)
                Accessible.name: "Progress"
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
            enabled: !StrixAppStoreShelf.job.busy && !Updater.busy
            Accessible.name: "Install " + root.app.name
            onClicked: StrixAppStoreShelf.install(root.app.attr)
        }
    }
}
