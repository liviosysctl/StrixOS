// What plays: the cover, the track and its buttons. Small and large are the cover itself, up to the
// edges, with the words on a strip at its foot; wide and tall set the words beside it.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    readonly property var player: Music.player
    readonly property bool sample: preview && !player
    readonly property bool there: !!player || sample
    readonly property string title: sample ? "Clair de lune" : player ? player.trackTitle || player.identity : ""
    readonly property string artist: sample ? "Claude Debussy" : player ? player.trackArtist || "" : ""
    readonly property string album: player ? player.trackAlbum || "" : ""
    readonly property string art: player ? player.trackArtUrl || "" : ""
    readonly property bool plays: !!player && player.isPlaying
    readonly property bool whole: small || large

    padding: there && whole ? 0 : Theme.space4

    component Buttons: Row {
        spacing: Theme.space2
        Act { anchors.verticalCenter: parent.verticalCenter; iconName: "skip-back"; what: "Back"; enabled: widget.sample || !!widget.player && widget.player.canGoPrevious; onClicked: widget.player.previous() }
        // Large it stands right under the title
        PlayButton { width: Theme.control + (widget.large ? 0 : Theme.space2); playing: widget.plays; enabled: widget.sample || !!widget.player && widget.player.canTogglePlaying; onClicked: widget.player.togglePlaying() }
        Act { anchors.verticalCenter: parent.verticalCenter; iconName: "skip-forward"; what: "Next"; enabled: widget.sample || !!widget.player && widget.player.canGoNext; onClicked: widget.player.next() }
    }
    component Art: Item {
        id: art
        property real radius: Theme.radiusMd
        Rectangle { anchors.fill: parent; visible: !picture.shown; radius: art.radius; color: Theme.alpha(Theme.surfaceSunken, 0.55); border.width: Theme.lineHair; border.color: Theme.glassEdge }
        Disc { visible: !picture.shown; anchors.centerIn: parent; width: Math.min(art.width, art.height) - 2 * Theme.space3; height: width }
        Picture { id: picture; anchors.fill: parent; radius: art.radius; source: widget.art }
    }

    // Nothing plays: the record stands still
    Item {
        visible: !widget.there
        anchors.fill: parent
        Disc { id: still; width: widget.wide ? parent.height : widget.small ? 64 : Math.min(parent.width, 224); height: width }
        Column {
            anchors { right: parent.right; bottom: parent.bottom }
            width: widget.wide ? parent.width - still.width - Theme.space5 : parent.width
            spacing: Theme.space1
            Label { width: parent.width; text: "Nothing plays"; textStyle: "heading"; elide: Text.ElideRight }
            Label { visible: !widget.small; width: parent.width; wrapMode: Text.Wrap; text: "The track shows here once a player starts."; textStyle: "caption"; color: Theme.textMuted }
            Label { visible: widget.small && !!Music.app; width: parent.width; elide: Text.ElideRight; text: "Open " + (Music.app ? Music.app.name : ""); textStyle: "caption"; color: Theme.textMuted }
            Item { visible: go.visible; width: 1; height: Theme.space1 }
            Button { id: go; visible: !widget.small && !!Music.app; text: "Open " + (Music.app ? Music.app.name : ""); onClicked: Music.openApp() }
        }
    }
    opens: !there && small && Music.app ? "Open " + Music.app.name : ""
    onOpened: Music.openApp()

    // The cover alone
    Art {
        visible: widget.there && widget.whole
        anchors.fill: parent
        radius: widget.radius
        Strip {
            radius: widget.radius
            height: widget.small ? 60 : 124
            Column {
                visible: opacity > 0
                opacity: widget.small && widget.answersNow ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                y: widget.small ? 9 : Theme.space3
                width: parent.width
                Label { width: parent.width; elide: Text.ElideRight; text: widget.title; textStyle: widget.small ? "label" : "subtitle" }
                Label { width: parent.width - (widget.large ? controls.width : 0); height: widget.large ? 24 : implicitHeight; elide: Text.ElideRight; text: widget.large && widget.album !== "" ? widget.artist + ", " + widget.album : widget.artist; textStyle: "caption"; color: Theme.textMuted }
            }
            Buttons {
                id: controls
                visible: opacity > 0
                opacity: widget.large || widget.answersNow ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                x: widget.large ? parent.width - width + Theme.space2 : (parent.width - width) / 2
                y: widget.large ? Theme.space3 + 30 : (parent.height - height) / 2
            }
            Scrub { visible: widget.large; anchors { bottom: parent.bottom; bottomMargin: Theme.space2 } width: parent.width; player: widget.player; live: widget.live && widget.large }
        }
        HoverHandler { id: near }
    }
    readonly property bool answersNow: near.hovered && !arranging && !preview

    // The cover and the words
    Item {
        visible: widget.there && !widget.whole
        anchors.fill: parent
        Art { id: art; width: widget.tall ? parent.width : Math.min(parent.height, parent.width * 0.45); height: width }
        Item {
            id: words
            anchors { right: parent.right; bottom: parent.bottom }
            width: widget.tall ? parent.width : parent.width - art.width - Theme.space4
            height: widget.tall ? parent.height - art.height - Theme.space3 : parent.height
            Column {
                y: widget.tall ? 0 : -3
                width: parent.width
                Label { width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2; text: widget.title; textStyle: "heading" }
                Label { width: parent.width; elide: Text.ElideRight; text: widget.artist; textStyle: "caption"; color: Theme.textMuted }
            }
            Scrub { anchors { bottom: keys.top; bottomMargin: widget.tall ? Theme.space1 : 0 } width: parent.width; player: widget.player; live: widget.live && !widget.whole }
            Buttons { id: keys; x: widget.tall ? (parent.width - width) / 2 : -Theme.space2; anchors { bottom: parent.bottom; bottomMargin: -Theme.space2 } }
        }
    }
}
