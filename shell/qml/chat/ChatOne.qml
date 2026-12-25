// What there is to one of the staff beside a talk with it: what it remembers, what it does on a
// schedule, and what it costs.
import QtQuick
import Strix
import ".."

ChatPanel {
    id: root

    property string who: "glados"
    /// 0 the memory, 1 the schedule, 2 the costs
    property int part: 0
    title: Staff.name(root.who)
    onPartChanged: tabs.currentIndex = root.part
    Component.onCompleted: tabs.currentIndex = root.part

    Column {
        anchors { fill: parent; rightMargin: root.inset }
        spacing: Theme.space4
        // With several in the talk, whose
        Row {
            visible: root.app.session !== null && root.app.session.several
            spacing: Theme.space2
            Repeater {
                model: root.app.session ? root.app.session.who : []
                ChatFace { required property string modelData; one: root.app.store.one(modelData); chosen: root.who === modelData; onClicked: root.app.beside = { kind: "one", who: modelData, part: tabs.currentIndex } }
            }
        }
        Segmented { id: tabs; model: ["Remembers", "On a schedule", "Costs"] }
        Loader {
            width: parent.width
            height: parent.height - y
            sourceComponent: [memory, jobs, costs][tabs.currentIndex]
        }
    }
    Component { id: memory; ChatMemory { app: root.app; who: root.who } }
    Component { id: jobs; ChatJobs { app: root.app; who: root.who } }
    Component { id: costs; ChatCosts { app: root.app; who: root.who } }
}
