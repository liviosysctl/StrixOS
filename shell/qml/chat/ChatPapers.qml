// The files of a project. New ones come in by the plus or by dropping them on the window.
import QtQuick
import Strix
import "ChatLists.js" as Lists

Column {
    id: root

    required property var app
    /// { id, files: [{ name, size, updated_at, who }] }
    property var project: null
    readonly property var files: root.project ? root.project.files || [] : []
    /// A file was added
    signal changed()

    ChatTitle { width: parent.width; text: "Files"; ChatAct { iconName: "plus"; says: "Add files"; onClicked: root.app.chooseFor(root.project.id) } }
    Connections { target: root.app; function onAdded(project) { if (root.project && project === root.project.id) root.changed() } }
    Repeater {
        model: root.files
        ChatFileLine {
            required property var modelData
            x: -Theme.space2
            width: root.width + 2 * Theme.space2
            file: modelData
            detail: Lists.when(modelData.updated_at)
            selected: root.app.besideKind === "file" && root.app.beside.name === modelData.name
            onClicked: root.app.show({ project: root.project.id, name: modelData.name })
        }
    }
    Label { visible: root.files.length === 0; width: parent.width; height: Theme.control; color: Theme.textMuted; text: "No files yet." }
}
