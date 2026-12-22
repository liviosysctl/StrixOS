// A picture or a folder of pictures, looked for in the folders of this PC or typed as a path. A press
// on a folder goes into it; "This folder" takes it as it is, a press on a picture takes that one.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Strix

Column {
    id: root

    /// What is chosen: a path, ~ being the home folder, or ""
    property string value: ""
    property alias input: field.field
    signal taken(string value)

    readonly property string home: Quickshell.env("HOME") || "/"
    function full(path) { return path.replace(/^~(?=\/|$)/, root.home) }
    function brief(path) { return path === root.home || path.startsWith(root.home + "/") ? "~" + path.slice(root.home.length) : path }
    readonly property bool single: /\.(jpe?g|png|webp|avif)$/i.test(value)
    /// The folder that is looked at
    property string at: ""
    Component.onCompleted: {
        const from = full(value)
        at = value === "" ? home + "/Pictures" : single ? from.replace(/\/[^/]*$/, "") || "/" : from
        field.text = value
    }
    function take(path) { field.text = brief(path); root.taken(field.text) }

    spacing: Theme.space2
    FolderListModel {
        id: files
        folder: root.at === "" ? "" : "file://" + encodeURI(root.at).replace(/#/g, "%23").replace(/\?/g, "%3F")
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"]
        caseSensitive: false
        showDirsFirst: true
        showOnlyReadable: true
    }
    TextField {
        id: field
        width: parent.width
        focus: true
        placeholderText: "~/Pictures"
        // Typed or chosen, every change shows on the widget at once
        onTextChanged: if (text.trim() !== root.value) root.taken(text.trim())
    }
    Item {
        width: parent.width
        height: Theme.control
        IconButton { id: up; x: -Theme.space2; iconName: "arrow-up"; enabled: root.at !== "/"; Accessible.name: "The folder above"; onClicked: root.at = root.at.replace(/\/[^/]*$/, "") || "/" }
        Label { x: up.width; width: parent.width - x - use.width - Theme.space2; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideLeft; text: root.brief(root.at); textStyle: "caption"; color: Theme.textMuted }
        Button { id: use; anchors.right: parent.right; variant: "quiet"; text: "This folder"; onClicked: root.take(root.at) }
    }
    ListView {
        id: list
        width: parent.width
        height: Math.min(6, count) * Theme.control
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: files
        delegate: Line {
            id: line
            required property string fileName
            required property string filePath
            required property bool fileIsDir
            modelData: null
            width: ListView.view.width - 2 * Theme.space2
            row: ({ text: fileName, on: filePath === root.full(root.value), icon: fileIsDir ? "folder" : "image" })
            onPressed: if (fileIsDir) root.at = filePath; else root.take(filePath)
        }
    }
    Label { visible: files.status === FolderListModel.Ready && files.count === 0; text: "No folders and no pictures in here."; textStyle: "caption"; color: Theme.textMuted }
}
