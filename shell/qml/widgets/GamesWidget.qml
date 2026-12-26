// The games played last on Steam. A press starts one.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    Use { of: Games; when: widget.live }
    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Hours }
    readonly property var first: Games.list[0] || null
    readonly property int lately: Games.list.reduce((n, g) => n + g.lately, 0)
    readonly property bool one: small || tall

    padding: first && small ? 0 : Theme.space4

    function hours(minutes) { return minutes < 60 ? minutes + " min" : Math.round(minutes / 60) + " h" }
    function played(g) { return !g ? "" : g.last ? Words.ago(g.last, clock.date) : "Not played yet" }

    Nothing {
        visible: !widget.first
        iconName: "gamepad-2"
        title: Games.state === "none" ? "No games yet" : ""
        text: Games.state === "none" && !widget.small ? "What Steam installs on this PC shows here." : ""
        action: Games.state === "none" && !widget.small ? "Open Steam" : ""
        onTriggered: Quickshell.execDetached(["xdg-open", "steam://open/games"])
    }

    component Game: Item {
        id: game
        property var it: null
        property bool words: true
        property real corner: Theme.radiusMd
        visible: !!it
        // Under the pointer the cover gives way a little and the light comes out around it
        FrameCard {
            id: card
            width: parent.width
            height: parent.height - (game.words ? 36 : 0)
            radius: game.corner
            Accessible.name: game.it ? "Play " + game.it.name : ""
            onClicked: Games.play(game.it.id)
            Label { visible: !art.shown; x: Theme.space2; y: Theme.space2; width: parent.width - 2 * x; height: parent.height - 2 * y; wrapMode: Text.Wrap; elide: Text.ElideRight; text: game.it ? game.it.name : ""; textStyle: "label"; verticalAlignment: Text.AlignTop }
            Picture { id: art; anchors.fill: parent; radius: game.corner; source: game.it && game.it.cover ? "file://" + game.it.cover : "" }
            // What a press does: the sign to play over the picture
            Rectangle {
                anchors.fill: parent
                radius: game.corner
                color: Theme.alpha(Theme.background, card.down ? 0.7 : 0.55)
                opacity: card.hovered || card.visualFocus ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                Icon { anchors.centerIn: parent; name: "play"; size: 24; color: Theme.accentText; tinted: false }
            }
        }
        Label { visible: game.words; y: card.height + 6; width: parent.width; height: 30; verticalAlignment: Text.AlignTop; lineHeight: 15; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: !game.it ? "" : card.hovered ? widget.hours(game.it.minutes) + " played" : game.it.name; textStyle: "caption"; color: card.hovered ? Theme.text : Theme.textMuted }
    }

    // Small: the last one, its picture up to the edges
    Game { visible: widget.small && !!widget.first; anchors.fill: parent; it: widget.first; words: false; corner: widget.radius }
    Strip {
        visible: widget.small && !!widget.first
        radius: widget.radius
        height: 52
        Column {
            y: 9
            width: parent.width
            Label { width: parent.width; elide: Text.ElideRight; text: widget.first ? widget.first.name : ""; textStyle: "label" }
            Label { width: parent.width; elide: Text.ElideRight; text: widget.first && widget.first.last ? "Played " + widget.played(widget.first) : "Not played yet"; textStyle: "caption"; color: Theme.textMuted }
        }
    }
    // Tall: the last one, and for how long
    Game { visible: widget.tall && !!widget.first; width: parent.width; height: Math.min(parent.height - 84, width * 1.5); it: widget.first; words: false }
    Column {
        visible: widget.tall && !!widget.first
        anchors.bottom: parent.bottom
        width: parent.width
        Label { width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2; text: widget.first ? widget.first.name : ""; textStyle: "heading" }
        Label { width: parent.width; elide: Text.ElideRight; text: widget.played(widget.first); textStyle: "caption"; color: Theme.textMuted }
        Label { width: parent.width; elide: Text.ElideRight; text: widget.first ? widget.hours(widget.first.minutes) + " in all" : ""; textStyle: "caption"; color: Theme.textMuted }
    }
    // Wide and large: the last ones side by side, their pictures upright as Steam has them
    Item {
        visible: !widget.one && !!widget.first
        anchors.fill: parent
        Label { id: head; visible: widget.large; text: "Played last"; textStyle: "caption"; color: Theme.textMuted }
        Label { visible: widget.large && widget.lately > 0; anchors.right: parent.right; text: widget.hours(widget.lately) + " in two weeks"; textStyle: "caption"; color: Theme.textMuted }
        Grid {
            id: shelf
            y: widget.large ? 28 : 0
            readonly property int lines: widget.large ? Math.max(1, Math.round((parent.height - y) / 146)) : 1
            readonly property real tall_: (parent.height - y - (lines - 1) * Theme.space3) / lines
            columns: Math.max(2, Math.round((parent.width + Theme.space3) / ((tall_ - 36) / 1.5 + Theme.space3)))
            columnSpacing: Theme.space3
            rowSpacing: Theme.space3
            Repeater {
                model: widget.one ? [] : Games.list.slice(0, shelf.columns * shelf.lines)
                Game { required property var modelData; it: modelData; width: (shelf.parent.width - (shelf.columns - 1) * Theme.space3) / shelf.columns; height: shelf.tall_ }
            }
        }
    }
}
