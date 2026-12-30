// What can be done with a picture or a recording that was made, as a row of small buttons:
// CaptureNote and PicturesPanel have it.
import QtQuick
import Quickshell
import Strix

Row {
    id: root

    required property string path
    readonly property bool picture: !path.endsWith(".mp4")
    /// A button was pressed: what holds the row may close
    signal done()

    spacing: 0

    component Do: IconButton {
        id: act
        property string name
        property var run
        onClicked: { act.run(root.path); root.done() }
        Hint { of: act; text: act.name }
    }
    Do { visible: !root.picture; iconName: "play"; name: "Play"; run: Captures.show }
    Do { visible: root.picture; iconName: "pencil"; name: "Draw on it"; run: path => Captures.run("draw", path) }
    Do { visible: root.picture; iconName: "type"; name: "Read the text"; run: path => Captures.run("read", path) }
    Do { iconName: "copy"; name: "Copy"; run: Captures.copy }
    Do { visible: root.picture && Butler.on && Butler.chat; iconName: "top-hat"; name: "Give it to " + Butler.name; run: path => Butler.ask("", [path]) }
    Do { iconName: "folder"; name: "Show the folder"; run: Captures.showFolder }
    Do { iconName: "trash-2"; name: "Delete"; run: Captures.trash }
}
