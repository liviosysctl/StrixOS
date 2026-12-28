// What a file looks like: the picture itself, the first picture of a video, the beginning of a text on its sheet, and
// for all else a sheet with its ending in the colour one knows it by.
import QtQuick
import QtQuick.Effects
import Strix
import "FilesWords.js" as Words

Item {
    id: root

    required property var of
    required property var store
    /// As small as a line of the list
    property bool mini: false
    readonly property string kind: of.kind
    /// Of these the helper draws a small picture: a moment of a video, the first page, the cover of a song
    readonly property bool drawn: ["video", "pdf", "audio"].includes(kind)
    property string small: ""
    readonly property bool seen: kind === "image" || small !== ""
    readonly property bool shown: seen && picture.status === Image.Ready
    readonly property bool written: !mini && ["text", "code"].includes(kind) && words !== ""
    property string words: ""

    clip: true
    // A line of the list shows one file after the other: what belongs to the one before goes. It is asked for only when
    // one stays, so who scrolls past asks for nothing
    readonly property string mark: [of.path, of.time, of.size].join("\n")
    onMarkChanged: { words = ""; small = ""; if (!mini) stays.restart() }
    Timer { id: stays; interval: 120; running: !root.mini; onTriggered: root.look() }
    function look() {
        const at = mark, path = of.path
        if (["text", "code"].includes(kind) && (of.size ?? 0) > 0) store.ask({ do: "read", path: path }, got => { if (got && root?.mark === at) root.words = got.text.slice(0, 1400) }, () => {})
        else if (drawn && !Words.far(path) && !of.kept) store.ask({ do: "thumb", path: path, kind: kind }, got => { if (got && root?.mark === at) root.small = Words.url(got) }, () => {})
    }

    Image {
        id: picture
        anchors.fill: parent
        visible: root.shown
        asynchronous: true
        autoTransform: true
        fillMode: Image.PreserveAspectCrop
        // A page begins at its top
        verticalAlignment: root.kind === "pdf" ? Image.AlignTop : Image.AlignVCenter
        sourceSize: root.mini ? Qt.size(64, 64) : Qt.size(560, 0)
        source: root.kind === "image" ? (root.mini && Words.far(root.of.path) ? "" : Words.url(root.of.path) + "?" + root.of.time) : root.small
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        layer.enabled: root.mini
        layer.effect: MultiEffect { maskEnabled: true; maskSource: round; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
    }
    Item { id: round; anchors.fill: parent; visible: false; layer.enabled: true; Rectangle { anchors.fill: parent; radius: Theme.radiusSm - 1 } }

    Icon { visible: root.mini && !root.shown; anchors.centerIn: parent; name: root.of.link && root.kind !== "folder" ? "arrow-up-right" : Words.icons[root.kind]; color: root.kind === "folder" ? Theme.accentText : Theme.textMuted; tinted: false }
    Icon { visible: !root.mini && root.kind === "folder"; anchors.centerIn: parent; size: 64; stroke: 1.4; name: "folder"; color: Theme.accentText; tinted: false }

    // The sheet: it goes on under the lower edge
    Item {
        visible: !root.mini && root.kind !== "folder" && !root.shown
        x: Math.round(parent.width * 0.2)
        y: Theme.space4
        width: parent.width - 2 * x
        height: parent.height
        RectangularShadow { anchors.fill: sheet; blur: 18; offset.y: 4; color: Qt.rgba(0, 0, 0, 0.6) }
        Rectangle {
            id: sheet
            anchors.fill: parent
            radius: 4
            // look: colour because it is a sheet of paper, the same one in every theme
            color: root.kind === "code" ? Theme.termBackground : "#f4f1ea"
            clip: true
            Text {
                readonly property bool code: root.kind === "code"
                visible: root.written
                x: 12; y: 10
                width: parent.width - 20
                height: parent.height
                clip: true
                text: root.words
                textFormat: Text.PlainText
                wrapMode: code ? Text.NoWrap : Text.Wrap
                lineHeight: 1.25
                // look: colour because it is the ink on that paper
                color: code ? Theme.termForeground : "#33312d"
                // look: font because code is seen in the letters of the terminal
                font.family: code ? "JetBrainsMono Nerd Font" : Theme.sans
                // As small as a page seen from afar: it is to be known again, not read
                font.pixelSize: code ? 7 : 8
            }
            Icon { visible: !root.written; anchors.horizontalCenter: parent.horizontalCenter; y: Math.max(8, (root.height - Theme.space4) / 2 - 18); size: 32; name: Words.icons[root.kind]; tinted: false; color: root.kind === "code" ? Theme.termForeground : Words.colours[root.kind] ?? Words.colours.other }
        }
    }
}
