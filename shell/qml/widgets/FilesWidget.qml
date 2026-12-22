// The files opened last, from the list every program of the desktop keeps; a press opens one again.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    Use { of: Recent; when: widget.live }
    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    readonly property var example: ["Holiday in Norway.pdf", "Budget 2027.ods", "Portrait.jpg", "notes.md", "Mixtape.flac", "Letter to the landlord.odt", "Concert.mp4", "Garden plan.svg"].map((n, i) => ({ path: "/" + n, name: n, folder: ["Documents", "Documents", "Pictures", "Code/strix", "Music", "Documents", "Videos", "Pictures"][i], at: new Date(clock.date.getTime() - (i * i + 0.3) * 3600000) }))
    readonly property var list: Recent.list.length || !preview ? Recent.list : example
    readonly property var signs: ({ png: "image", jpg: "image", jpeg: "image", webp: "image", svg: "image", gif: "image", mp4: "play", mkv: "play", webm: "play", mp3: "music", flac: "music", ogg: "music", wav: "music" })
    function sign(name) { return signs[name.split(".").pop().toLowerCase()] || (name.indexOf(".") < 0 ? "folder" : "file-text") }

    Nothing { visible: widget.list.length === 0; iconName: "file-text"; title: "Nothing opened yet"; text: "Files you open in your programs show here." }

    Column {
        id: lines
        visible: widget.list.length > 0
        anchors.fill: parent
        /// The time stands under the name where there is no room beside it
        readonly property bool narrow: widget.small || widget.tall
        readonly property bool two: !widget.wide
        readonly property real tall_: widget.small ? 38 : two ? 40 : (height - 20) / Math.max(1, Math.round((height - 20) / 23))
        readonly property int most: Math.max(1, Math.floor((height - 20) / tall_))
        spacing: 0
        Label { height: 20; verticalAlignment: Text.AlignTop; text: "Recent files"; textStyle: "caption"; color: Theme.textMuted }
        Repeater {
            model: widget.list.slice(0, lines.most)
            Item {
                id: line
                required property var modelData
                width: lines.width
                height: lines.tall_
                Accessible.role: Accessible.Button
                Accessible.name: "Open " + modelData.name
                Accessible.onPressAction: open()
                function open() { Quickshell.execDetached(["xdg-open", modelData.path]) }
                Rectangle {
                    anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
                    radius: Theme.radiusSm
                    color: Theme.alpha(Theme.text, tap.pressed ? 0.12 : over.hovered ? 0.07 : 0)
                    Behavior on color { ColorAnimation { duration: Theme.durFast } }
                }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: line.open() }
                Icon { id: icon; visible: !lines.narrow; anchors.verticalCenter: parent.verticalCenter; size: 16; name: widget.sign(line.modelData.name); color: Theme.textMuted }
                Label { id: name; x: lines.narrow ? 0 : 16 + Theme.space2; y: lines.two ? 3 : (parent.height - height) / 2; width: parent.width - x - (when.visible ? when.width + Theme.space3 : 0); elide: Text.ElideMiddle; text: line.modelData.name }
                Label { visible: lines.two; x: name.x; y: 20; width: name.width; elide: Text.ElideLeft; text: lines.narrow ? Words.ago(line.modelData.at, clock.date) : line.modelData.folder; textStyle: "caption"; color: Theme.textMuted }
                Label { id: when; visible: !lines.narrow; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: Words.ago(line.modelData.at, clock.date); textStyle: "caption"; color: Theme.textMuted }
            }
        }
    }
}
