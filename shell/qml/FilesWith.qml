// The programs a file can be opened with, the usual one first. What is ticked opens such files from now on.
pragma ComponentBehavior: Bound

import QtQuick
import Strix
import "FilesWords.js" as Words

Dialog {
    id: root

    required property var store
    property string path
    property string kind
    property var apps: []

    function ask(path) { root.path = path; store.ask({ do: "apps", path: path }, got => { kind = got.kind; apps = got.apps; always.checked = false; open() }) }
    function take(app) {
        if (always.checked) store.start(["gio", "mime", kind, Words.nameOf(app.file)])
        store.start(app.words ? store.terminal.concat("-e", app.words) : ["gio", "launch", app.file, path])
        accept()
    }

    width: 420
    height: contentItem.implicitHeight + topPadding + bottomPadding
    onOpened: rows.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason)

    contentItem: Column {
        spacing: Theme.space3
        Label { width: parent.width; text: "Open " + Words.brief(Words.nameOf(root.path)) + " with"; textStyle: "title"; wrapMode: Text.Wrap }
        Label { visible: root.apps.length === 0; width: parent.width; text: "No program on this PC says that it can open this."; color: Theme.textMuted; wrapMode: Text.Wrap }
        Column {
            width: parent.width
            Repeater {
                id: rows
                model: root.apps.slice(0, 8)
                ListRow {
                    required property var modelData
                    required property int index
                    width: parent.width
                    text: modelData.name
                    detail: index === 0 ? "Usual" : ""
                    iconName: "app-window"
                    onClicked: root.take(modelData)
                    Keys.onReturnPressed: clicked()
                    Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                    Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
                }
            }
        }
        CheckBox { id: always; visible: root.apps.length > 1; text: "From now on for all files like this" }
        Row { anchors.right: parent.right; Button { text: "Cancel"; variant: "quiet"; onClicked: root.reject() } }
    }
}
