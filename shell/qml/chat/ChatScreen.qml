// The screen of the one who works, as it is now. Livio only looks; the one button stops it. Pictures
// are asked for only while this is seen: the service answers when something has changed.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

ChatPanel {
    id: root

    /// docs/workplace.md
    required property var place
    readonly property var link: root.app.store.link
    ChatCall { id: line; store: root.app.store }
    readonly property bool looking: root.app.shown && root.place.state === "ready" && root.place.screen !== false
    property int frame: 0
    property string picture: ""
    property var log: []
    title: Staff.name(root.place.who) + (root.place.kind === "workshop" ? " works in the workshop" : " at the computer")
    acts: [Button { variant: "danger"; iconName: "square"; text: "Stop"; enabled: root.place.state !== "stopping"; onClicked: root.link.ask("workplace_stop", { id: root.place.id }, null, root.app.store.complain) }]

    onLookingChanged: root.look()
    Component.onCompleted: { root.look(); root.read() }
    readonly property string step: root.place.step || ""
    onStepChanged: root.read()
    function look() {
        if (!root.looking || root.asking) return
        root.asking = true
        line.ask("workplace_frame", { id: root.place.id, after: root.frame, width: 1280 }, r => {
            root.asking = false
            if (r && r.path) { root.frame = r.frame; root.picture = "file://" + r.path + "?" + r.frame }
            root.look()
        }, () => { root.asking = false; again.start() })
    }
    property bool asking: false
    Timer { id: again; interval: 3000; onTriggered: root.look() }
    function read() {
        const last = root.log.length > 0 ? root.log[0].n : 0
        line.ask("workplace_log", { id: root.place.id, after: last }, r => root.log = (r || []).filter(e => e.n > last).sort((a, b) => b.n - a.n).concat(root.log).slice(0, 200))
    }

    Rectangle {
        id: glass
        visible: root.place.screen !== false
        anchors { left: parent.left; right: parent.right; top: parent.top; rightMargin: root.inset }
        height: visible ? Math.round(width * 0.625) : 0
        color: Theme.surfaceSunken
        border { width: Theme.lineHair; color: Theme.borderStrong }
        // Two pictures one over the other: the old one stays until the new one is there
        Image { id: under; anchors { fill: parent; margins: 1 } fillMode: Image.PreserveAspectFit; mipmap: true }
        Image { anchors { fill: parent; margins: 1 } source: root.picture; asynchronous: true; cache: false; fillMode: Image.PreserveAspectFit; mipmap: true; onStatusChanged: if (status === Image.Ready) under.source = source }
        Label { visible: root.picture === ""; anchors.centerIn: parent; color: Theme.textMuted; text: root.place.state === "waiting" ? (root.place.ahead > 0 ? "It waits, " + Lists.count(root.place.ahead, "piece of work is", "pieces of work are") + " before it" : "It waits for a computer") : root.place.state === "starting" ? "The computer starts" : root.place.state === "stopping" ? "It stops" : "The picture comes" }
    }
    ListView {
        anchors { left: parent.left; right: parent.right; top: glass.bottom; bottom: parent.bottom; topMargin: glass.visible ? Theme.space4 : 0; rightMargin: root.inset }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.log
        header: Label { width: ListView.view.width; visible: root.step !== "" && (root.log.length === 0 || root.log[0].text !== root.step); height: visible ? 28 : 0; elide: Text.ElideRight; text: root.step }
        delegate: Item {
            id: done
            required property var modelData
            width: ListView.view.width
            height: 24
            Label { id: at; anchors.verticalCenter: parent.verticalCenter; width: 48; textStyle: "caption"; color: Theme.textFaint; text: Lists.clock(done.modelData.at) }
            Label { anchors { left: at.right; right: parent.right; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; color: done.modelData.ok === false ? Theme.error : done.modelData === root.log[0] ? Theme.text : Theme.textMuted; text: done.modelData.text }
        }
    }
}
