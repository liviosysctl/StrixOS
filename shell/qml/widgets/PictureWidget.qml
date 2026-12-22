// A photo, or the photos of a folder one after another, up to the edges of the plate.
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
    Picture {
        id: picture
        anchors.fill: parent
        visible: widget.shows
        radius: widget.radius
        source: widget.list.length ? "file://" + encodeURI(widget.list[widget.at] || widget.list[0]).replace(/#/g, "%23").replace(/\?/g, "%3F") : widget.preview ? Theme.wallpapers + "nocturne-trees.jpg" : ""
        HoverHandler { id: over }
    }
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
