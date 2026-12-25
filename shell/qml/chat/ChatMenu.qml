// What can be done with a talk, over its line at the left and from its head: rename, pin, put into a
// project, archive, export, delete. Deleted, it can be brought back for a few seconds.
//   menu.of(talk)
import QtQuick
import Strix

ChatPop {
    id: root

    required property var app
    readonly property var store: root.app.store
    /// A talk of the list (docs/talks.md)
    property var talk: null
    implicitWidth: 236
    delegate: MenuItem { iconName: subMenu ? "folder" : ""; shortcut: subMenu ? "›" : "" }
    function of(talk, item, x, y) { root.talk = talk; root.popup(item, x, y) }

    MenuItem { iconName: "pencil"; text: "Rename"; shortcut: "F2"; onTriggered: root.app.rename(root.talk.id) }
    MenuItem { iconName: "pin"; text: root.talk && root.talk.pinned ? "Unpin" : "Pin"; shortcut: "Ctrl P"; onTriggered: root.store.change(root.talk.id, { pinned: !root.talk.pinned }) }
    ChatPop {
        id: places
        title: "Put into a project"
        enabled: root.store.projects.length > 0
        MenuItem { leftPadding: 2 * Theme.space2 + Theme.icon; text: "None"; onTriggered: root.store.change(root.talk.id, { project: null }) }
        Instantiator {
            model: root.store.projects
            delegate: MenuItem { required property var modelData; iconName: "folder"; text: modelData.name; onTriggered: root.store.change(root.talk.id, { project: modelData.id }) }
            onObjectAdded: (index, object) => places.insertItem(index + 1, object)
            onObjectRemoved: (index, object) => places.removeItem(object)
        }
    }
    MenuItem { iconName: "inbox"; text: root.talk && root.talk.archived ? "Back out of the archive" : "Archive"; onTriggered: root.app.archive(root.talk) }
    MenuItem { iconName: "download"; text: "Export as Markdown"; shortcut: "Ctrl E"; onTriggered: root.app.exported(root.talk.id) }
    MenuSeparator {}
    MenuItem { iconName: "trash-2"; danger: true; text: "Delete"; onTriggered: root.app.remove(root.talk) }
}
