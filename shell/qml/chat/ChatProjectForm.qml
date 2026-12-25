// A new project: its name, who works on it, and what they are told.
import QtQuick
import Strix
import ".."

FocusScope {
    id: root

    required property var app
    property var who: ["glados"]
    property bool busy: false
    readonly property bool good: name.text.trim() !== ""

    function toField() { name.field.forceActiveFocus() }
    Component.onCompleted: Qt.callLater(root.toField)
    function make() {
        if (!root.good || root.busy) return
        root.busy = true
        const app = root.app
        app.store.link.ask("project_put", { name: name.text.trim(), staff: root.who, instructions: told.text.trim() }, r => {
            app.store.read("projects")
            if (root) app.openProject(r.id)
        }, why => { if (root) { root.busy = false; name.error = why } else app.store.complain(why) })
    }

    Column {
        anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -Theme.space5 }
        width: Math.min(420, root.width - 2 * Theme.space5)
        spacing: Theme.space5
        Label { textStyle: "title-lg"; text: "A new project" }
        TextField { id: name; width: parent.width; label: "Name"; focus: true; onTextChanged: error = ""; onAccepted: root.make() }
        Column {
            width: parent.width
            spacing: Theme.space2
            Label { textStyle: "label"; text: "Who works on it" }
            ChatFaces { plain: true; width: 280; staff: root.app.store.staff; chosen: root.who; onChose: id => root.who = root.who.indexOf(id) >= 0 ? root.who.filter(w => w !== id) : root.who.concat([id]) }
        }
        Column {
            width: parent.width
            spacing: Theme.space2
            Label { textStyle: "label"; text: "What they are told" }
            Rectangle {
                width: parent.width
                height: Math.max(84, told.implicitHeight + 2 * Theme.space2)
                radius: Theme.radiusMd
                color: Theme.alpha(Theme.surfaceSunken, 0.5)
                border { width: Theme.lineHair; color: told.activeFocus ? Theme.focus : Theme.alpha(Theme.text, 0.28) }
                ChatWords { id: told; x: Theme.space2; y: Theme.space2; width: parent.width - 2 * x; height: parent.height - 2 * y; font.pixelSize: 13; hint: "What always counts here. It can wait."; onSent: root.make(); Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason) }
            }
        }
        Row {
            spacing: Theme.space1
            Button { variant: "primary"; text: "Make the project"; enabled: root.good && !root.busy; loading: root.busy; onClicked: root.make() }
            Button { variant: "quiet"; text: "Leave it"; onClicked: root.app.back() }
        }
    }
}
