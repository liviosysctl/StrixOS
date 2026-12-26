// The log of a job as it is written (StrixAppUpdateJob, <name>.events): its steps and every line of
// Nix. Read only while it is shown.
import QtQuick
import QtQuick.Templates as T
import Quickshell.Io
import Strix

Item {
    id: root

    required property string events

    implicitHeight: 280

    /// Lines that came since the last look: Nix writes faster than a list is drawn
    property var fresh: []
    onEventsChanged: lines.clear()
    onVisibleChanged: if (visible) { lines.clear(); root.fresh = [] }

    Process {
        running: root.visible
        command: ["tail", "--lines=3000", "--follow=name", "--retry", root.events]
        stdout: SplitParser {
            onRead: line => {
                let event = null
                try { event = JSON.parse(line) } catch (e) { return }
                if (event.event === "start") { lines.clear(); root.fresh = [] }
                else if (event.event === "line") root.fresh.push(event.text)
                else if (event.event === "end" && event.message) root.fresh.push(event.message)
            }
        }
    }
    Timer {
        interval: 200
        repeat: true
        running: root.visible
        onTriggered: {
            if (root.fresh.length === 0) return
            for (const line of root.fresh) lines.append({ line: line })
            root.fresh = []
            if (lines.count > 3000) lines.remove(0, lines.count - 3000)
        }
    }

    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
    ListView {
        id: list
        /// It stays at the end until one turns back
        property bool follow: true
        anchors { fill: parent; topMargin: Theme.space3 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        activeFocusOnTab: true
        Accessible.role: Accessible.List
        Accessible.name: "Log"
        model: ListModel { id: lines }
        T.ScrollBar.vertical: ScrollBar { }
        FocusRing { target: list }
        onMovementEnded: follow = atYEnd
        onCountChanged: if (follow) Qt.callLater(positionViewAtEnd)
        delegate: Label {
            required property string line
            width: ListView.view.width
            text: line
            textStyle: "code"
            color: Theme.textMuted
            wrapMode: Text.WrapAnywhere
        }
    }
    Label { visible: lines.count === 0; anchors.centerIn: parent; textStyle: "caption"; color: Theme.textMuted; text: "Nothing was written yet." }
}
