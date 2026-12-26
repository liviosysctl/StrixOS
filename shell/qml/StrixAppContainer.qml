// What can be done to a container of the homelab, beside its facts (StrixAppItem): a terminal in
// it, its state and its snapshots (Instances, strix-instances). What interrupts it asks first, in
// place.
import QtQuick
import Strix

Column {
    id: root

    property string name
    property bool container: false
    readonly property bool on: container && visible && Instances.there
    readonly property var it: Instances.find(name)
    readonly property bool runs: !!it && it.status === "Running"
    readonly property bool busy: Instances.busy !== null
    property string asked: ""

    visible: container && Instances.there
    spacing: Theme.space2
    onNameChanged: asked = ""

    Binding { target: Instances; property: "watched"; value: root.name; when: root.on; restoreMode: Binding.RestoreBindingOrValue }

    Label { textStyle: "caption"; font.weight: Font.DemiBold; color: Theme.textMuted; text: "Container" }
    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
    Notice {
        visible: Instances.failed !== "" || root.asked !== ""
        width: parent.width
        kind: Instances.failed !== "" ? "error" : "info"
        word: Instances.failed !== "" ? "Failed" : ({ restart: "Restart it?", stop: "Shut it down?" })[root.asked] || ""
        text: Instances.failed !== "" ? Instances.failed + "." : root.asked === "restart" ? "What runs in it is gone for a few seconds." : "It stays off until it is started again."
        action: root.asked !== "" ? (root.asked === "restart" ? "Restart" : "Shut down") : ""
        onTriggered: { const what = root.asked; root.asked = ""; Instances.act(what, root.name) }
    }
    Label {
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.textMuted
        text: root.busy ? "Working on it …" : !root.it ? (Instances.asked ? "Its server does not know it." : "Asking its server …")
            : root.it.status + " on " + root.it.server + ", " + ((root.it.snapshots || []).length === 0 ? "no snapshot" : (root.it.snapshots || []).length + " snapshots")
    }
    Flow {
        width: parent.width
        spacing: Theme.space2
        Button { visible: root.runs; iconName: "terminal"; text: "Shell"; onClicked: Instances.shell(root.name) }
        Button { visible: root.runs; enabled: !root.busy; iconName: "rotate-cw"; text: "Restart"; onClicked: root.asked = "restart" }
        Button { visible: root.runs; enabled: !root.busy; iconName: "power"; text: "Shut down"; onClicked: root.asked = "stop" }
        Button { visible: !!root.it && root.it.status === "Stopped"; enabled: !root.busy; iconName: "play"; text: "Start"; onClicked: Instances.act("start", root.name) }
        Button { visible: !!root.it; enabled: !root.busy; iconName: "camera"; text: "Snapshot"; onClicked: Instances.act("snapshot", root.name) }
        Button { visible: !!root.it; iconName: "arrow-up-right"; text: "Incus"; onClicked: Instances.web(root.name) }
    }
}
