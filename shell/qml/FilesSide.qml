// The list at the left: the search, the folders of the home, what one pinned, the drives with what is left on them, what
// is being copied, and the trash. Files can be dropped on every one of them.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Strix
import "FilesWords.js" as Words

FocusScope {
    id: root

    required property var store
    property string path
    property string title
    property var pins: []
    /// The search looks into the files as well
    property bool inside: false
    readonly property alias words: find.text
    readonly property bool typing: find.field.activeFocus
    signal opened(string path)
    signal unpinned(string path)
    signal ejected(var drive)
    signal mounted(string uri)
    signal connecting()
    signal searched(string words)
    signal dropped(var paths, string to, bool copies)
    function search() { find.field.forceActiveFocus(Qt.ShortcutFocusReason); find.field.selectAll() }
    function clear() { find.text = "" }

    readonly property int inset: Theme.space3
    width: 256
    Rectangle { anchors.right: parent.right; width: Theme.lineHair; height: parent.height; color: Theme.border }

    component Place: ListRow {
        id: place
        property string path
        property bool takes: true
        width: parent?.width ?? 0
        height: Theme.control + Theme.lineBold
        leftPadding: Theme.space3
        selected: path !== "" && root.path === path && root.words === "" || over.containsDrag
        onClicked: if (path !== "") root.opened(path)
        onActiveFocusChanged: if (activeFocus) lane.sight(place)
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
        Keys.onReturnPressed: clicked()
        DropArea { id: over; enabled: place.takes; anchors.fill: parent; keys: ["text/uri-list"]; onDropped: drop => { root.dropped(drop.urls.map(Words.local), place.path, drop.proposedAction === Qt.CopyAction); drop.accept() } }
    }
    component Head: Label { x: Theme.space3; height: Theme.control; verticalAlignment: Text.AlignBottom; bottomPadding: Theme.space1; textStyle: "caption"; color: Theme.textMuted }

    Item {
        id: head
        x: root.inset; y: Theme.space4
        width: root.width - 2 * x
        height: Theme.control
        Label { x: Theme.space3; width: parent.width - x; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; textStyle: "subtitle"; font.weight: Font.Medium; text: root.title }
    }
    Column {
        id: top
        x: root.inset
        y: head.y + head.height + Theme.space4
        width: root.width - 2 * x
        SearchField {
            id: find
            width: parent.width
            soft: true
            placeholderText: "Find in here"
            onTextChanged: wait.restart()
            Keys.onEscapePressed: event => { if (text === "") event.accepted = false; else text = "" }
            Timer { id: wait; interval: 220; onTriggered: root.searched(find.text.trim()) }
        }
        CheckBox { visible: find.text !== ""; x: Theme.space3; height: Theme.control + Theme.space2; text: "In the texts as well"; checked: root.inside; onToggled: { root.inside = checked; wait.restart(); find.field.forceActiveFocus(Qt.OtherFocusReason) } }
    }
    // Between the search and the trash, to be scrolled where the window is low
    Flickable {
        id: lane
        x: root.inset
        y: top.y + top.height
        width: root.width - 2 * x
        height: foot.y - y
        contentHeight: list.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        acceptedButtons: Qt.NoButton
        interactive: contentHeight > height
        T.ScrollBar.vertical: ScrollBar { parent: root; anchors { right: parent.right; top: lane.top; bottom: lane.bottom } }
        function sight(place) {
            const y = place.mapToItem(list, 0, 0).y, frame = Theme.space2
            if (y < list.height) contentY = Math.max(0, Math.min(y - frame, Math.max(contentY, Math.min(contentHeight, y + place.height + frame) - height)))
        }
        Column {
            id: list
            width: parent.width
            Item { width: 1; height: Theme.space3 }
            Repeater { model: root.store.folders; Place { required property var modelData; text: modelData.name; path: modelData.path; iconName: modelData.icon } }
            Head { visible: root.pins.length > 0; text: "Pinned" }
            Repeater {
                model: root.pins
                Place {
                    id: pin
                    required property string modelData
                    text: Words.nameOf(modelData); path: modelData; iconName: "pin"
                    rightPadding: off.visible ? off.width : Theme.space2
                    IconButton { id: off; visible: pin.hovered || hovered; anchors { right: parent.right; verticalCenter: parent.verticalCenter } focusPolicy: Qt.NoFocus; iconName: "x"; Accessible.name: "Take the pin off"; onClicked: root.unpinned(pin.path) }
                }
            }
            Head {
                text: "Drives"
                width: list.width - 2 * Theme.space3
                IconButton { id: plus; anchors { right: parent.right; rightMargin: -Theme.space2; bottom: parent.bottom } implicitWidth: 30; implicitHeight: 30; iconName: "plus"; focusPolicy: Qt.NoFocus; Accessible.name: "Connect to a server"; onClicked: root.connecting(); ToolTip { text: "Connect to a server"; visible: plus.hovered } }
            }
            Repeater {
                model: root.store.drives
                Column {
                    id: drive
                    required property var modelData
                    width: list.width
                    Place {
                        id: way
                        text: drive.modelData.name; path: drive.modelData.path; iconName: drive.modelData.icon
                        detail: out.visible ? "" : drive.modelData.uri ? "Open" : drive.modelData.net ? "" : Words.size(drive.modelData.free) + " free"
                        takes: path !== ""
                        onClicked: if (drive.modelData.uri) root.mounted(drive.modelData.uri)
                        IconButton { id: out; visible: drive.modelData.loose && (way.hovered || hovered); anchors { right: parent.right; verticalCenter: parent.verticalCenter } focusPolicy: Qt.NoFocus; iconName: "log-out"; Accessible.name: "Let go of it"; onClicked: root.ejected(drive.modelData); ToolTip { text: drive.modelData.net ? "Close it" : "Let go of it, to pull it out"; visible: out.hovered } }
                    }
                    Item { visible: !drive.modelData.net; width: parent.width; height: Theme.space2; ProgressBar { x: Theme.space3; width: parent.width - 2 * x; value: 1 - drive.modelData.free / Math.max(1, drive.modelData.all) } }
                }
            }
        }
    }
    Column {
        id: foot
        x: root.inset
        y: root.height - height - Theme.space3
        width: root.width - 2 * x
        Repeater {
            model: Object.keys(root.store.jobs)
            Item {
                id: job
                required property string modelData
                readonly property var of: root.store.jobs[modelData] ?? { title: "", done: 0, total: 0 }
                width: parent.width
                height: 54
                ProgressBar { x: Theme.space3; width: parent.width - x - 40; label: job.of.verb + " " + job.of.title; valueText: job.of.total > 0 ? Math.round(100 * job.of.done / job.of.total) + "%" : ""; value: job.of.total > 0 ? job.of.done / job.of.total : 0 }
                IconButton { anchors { right: parent.right } focusPolicy: Qt.NoFocus; iconName: "x"; Accessible.name: "Stop it"; onClicked: root.store.stop(job.modelData) }
            }
        }
        Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
        Item { width: 1; height: Theme.space2 }
        Place { text: "Trash"; path: "trash:"; iconName: "trash-2"; detail: root.store.trash > 0 ? root.store.trash : "Empty" }
    }
}
