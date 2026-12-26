// A photo, or the photos of a folder up to the edges of the plate: the next one stands on the back, and the card turns
// over to it.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    /// A picture or a folder
    property string path: ""
    /// How long one of a folder stays
    property int minutes: 10

    Folder { id: folder; path: widget.path }
    property int at: 0
    readonly property var list: folder.list
    readonly property bool shows: list.length > 0 || preview && path === ""
    // One after another by the clock, so two frames with one folder show the same and a restart
    // does not begin with the first again
    function byClock() { if (list.length > 1) at = Math.floor(Date.now() / 60000 / Math.max(1, minutes)) % list.length; else at = 0 }
    onListChanged: byClock()
    onMinutesChanged: byClock()
    onLiveChanged: if (live) byClock()
    Timer { interval: Math.max(1, widget.minutes) * 60000; running: widget.live && widget.list.length > 1; repeat: true; onTriggered: widget.at = (widget.at + 1) % widget.list.length }

    padding: shows ? 0 : Theme.space4

    Nothing {
        visible: !widget.shows && folder.state !== "looking"
        iconName: folder.state === "none" ? "image" : "image-off"
        title: folder.state === "none" ? "A photo of yours" : folder.state === "missing" ? "Not found" : "No pictures"
        text: widget.small ? "" : folder.state === "none" ? "A single one, or a folder that turns its pages." : folder.state === "missing" ? "There is nothing at " + widget.path + "." : "The folder holds none this PC can show."
        action: folder.state === "none" ? "Choose" : "Choose another"
        onTriggered: widget.setup()
    }
    readonly property string source: list.length ? "file://" + encodeURI(list[at] || list[0]).replace(/#/g, "%23").replace(/\?/g, "%3F") : preview ? Theme.wallpapers + "nocturne-trees.jpg" : ""
    onSourceChanged: turn()
    Component.onCompleted: turn()
    /// The side one does not see gets the next picture. The card turns when it is read (`look`), so none turns to an
    /// empty side. The first one comes on the front
    function turn() {
        const seen = card.turned ? back : front
        if (String(seen.source) === "" || !live) { seen.source = source; return }
        if (String(seen.source) !== source) { (card.turned ? front : back).source = source; look() }
    }
    function look() {
        const seen = card.turned ? back : front, next = card.turned ? front : back
        if (String(next.source) === source && String(seen.source) !== source && (next.shown || next.failed)) card.turned = !card.turned
    }
    FlipCard {
        id: card
        anchors.fill: parent
        visible: widget.shows
        // It is looked at; what can be done stands on the strip
        enabled: false
        radius: widget.radius
        beam: false
        glows: false
        turned: false
        front: Picture { id: front; anchors.fill: parent; radius: widget.radius; onShownChanged: widget.look(); onFailedChanged: widget.look() }
        back: Picture { id: back; anchors.fill: parent; radius: widget.radius; onShownChanged: widget.look(); onFailedChanged: widget.look() }
    }
    HoverHandler { id: over; enabled: widget.shows }
    // Under the pointer: which one it is, and on to the next
    Strip {
        visible: opacity > 0
        opacity: over.hovered && !widget.arranging && !widget.preview && widget.list.length > 1 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        radius: widget.radius
        height: 40
        Label { anchors.verticalCenter: parent.verticalCenter; text: (widget.at + 1) + " of " + widget.list.length; textStyle: "caption" }
        Row {
            anchors { right: parent.right; rightMargin: -Theme.space2; verticalCenter: parent.verticalCenter }
            Act { iconName: "chevron-left"; what: "Back"; onClicked: widget.at = (widget.at + widget.list.length - 1) % widget.list.length }
            Act { iconName: "chevron-right"; what: "Next"; onClicked: widget.at = (widget.at + 1) % widget.list.length }
        }
        HoverHandler {}
    }
}
