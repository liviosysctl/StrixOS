// The media player of the dock: the sound as bars on top, the cover, the track, where it is, and the
// buttons. Only what the player can do is there. With several players one is chosen at the foot; it
// stays until another one starts to play (Music).
import QtQuick
import Quickshell.Services.Mpris
import Strix
import qs.widgets.parts
import qs.widgets.read

Item {
    id: root

    required property var player
    /// Space and Enter play and pause when it opens
    readonly property Item first: play

    readonly property real length: player && player.lengthSupported ? player.length : 0
    readonly property bool timed: length > 0 && player.positionSupported
    readonly property bool jumps: timed && player.canSeek
    readonly property bool skips: !!player && (player.canGoNext || player.canGoPrevious)
    readonly property bool loud: !!player && player.volumeSupported && player.canControl
    readonly property bool mixes: !!player && player.shuffleSupported && player.canControl
    readonly property bool loops: !!player && player.loopSupported && player.canControl

    function clock(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

    implicitWidth: 384
    implicitHeight: sound.height + plate.height

    // MPRIS tells the position only after a jump: it is asked for every second
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.timed && root.player.isPlaying
        onTriggered: root.player.positionChanged()
    }

    // The sound stands on the player like hatching on a plate
    Visualizer {
        id: sound
        width: parent.width
        height: Theme.space6
        values: Spectrum.values
    }
    Binding { target: Spectrum; property: "forDock"; value: true }

    Surface {
        id: plate
        y: sound.height
        width: parent.width
        height: rows.height + 2 * inset
        elevation: "panel"
        inset: Theme.space3
        stage: true

        Column {
            id: rows
            x: plate.inset
            y: plate.inset
            width: parent.width - 2 * plate.inset
            spacing: Theme.space2

            Item {
                width: parent.width
                height: 112

                Picture {
                    id: cover
                    width: parent.height
                    height: width
                    radius: Theme.radiusMd
                    source: root.player ? root.player.trackArtUrl : ""
                    Icon { anchors.centerIn: parent; visible: !cover.shown; name: "music"; size: Theme.space5; color: Theme.textFaint }
                }
                Column {
                    anchors { left: cover.right; leftMargin: Theme.space4; right: parent.right; verticalCenter: parent.verticalCenter }
                    Label { width: parent.width - (window.visible ? window.width : 0); text: root.player ? root.player.trackTitle || root.player.identity : ""; textStyle: "subtitle"; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                    Label { width: parent.width; visible: text !== ""; text: root.player ? root.player.trackArtist : ""; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
                    Label { width: parent.width; visible: text !== ""; text: root.player ? root.player.trackAlbum : ""; textStyle: "caption"; color: Theme.textFaint; elide: Text.ElideRight }
                }
                Key {
                    id: window
                    anchors { right: parent.right; rightMargin: -Theme.space1; top: parent.top; topMargin: -Theme.space1 }
                    visible: Music.hasWindow
                    iconName: "arrow-up-right"
                    what: root.player ? "Show " + root.player.identity : ""
                    onClicked: { Popups.close(); Music.front() }
                }
            }

            // Where the track is: a click or a pull on the line, or the arrow keys, 5 seconds each
            Item {
                width: parent.width
                height: Theme.space5
                visible: root.timed
                Label {
                    id: gone
                    width: Theme.space6
                    height: parent.height
                    text: root.clock(root.jumps ? line.value : root.player ? root.player.position : 0)
                    textStyle: "micro"
                    color: Theme.textMuted
                }
                Line {
                    id: line
                    visible: root.jumps
                    x: gone.width
                    width: parent.width - 2 * x
                    height: parent.height
                    to: root.length
                    stepSize: 5
                    now: root.player ? root.player.position : 0
                    Accessible.name: "Position"
                    onChosen: value => root.player.position = value
                }
                Rectangle {
                    visible: !root.jumps
                    x: gone.width
                    width: parent.width - 2 * x
                    height: Theme.lineHair
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.borderStrong
                    Rectangle { height: parent.height; width: root.timed ? parent.width * Math.min(1, root.player.position / root.length) : 0; color: Theme.accentText }
                }
                Label {
                    anchors.right: parent.right
                    height: parent.height
                    text: root.clock(root.length)
                    textStyle: "micro"
                    color: Theme.textMuted
                }
            }

            Item {
                width: parent.width
                height: Theme.control
                Row {
                    x: -Theme.space1
                    spacing: Theme.space1
                    Key { visible: root.skips; enabled: root.player && root.player.canGoPrevious; iconName: "skip-back"; what: "The last track"; keys: Hotkeys.of("previous-track"); onClicked: root.player.previous() }
                    Key {
                        id: play
                        enabled: !!root.player && root.player.canTogglePlaying
                        iconName: root.player && root.player.isPlaying ? "pause" : "play"
                        what: root.player && root.player.isPlaying ? "Pause" : "Play"
                        keys: Hotkeys.of("play")
                        // The one in one's hand stays, also when another one plays on
                        onClicked: { Music.choose(root.player); root.player.togglePlaying() }
                    }
                    Key { visible: root.skips; enabled: root.player && root.player.canGoNext; iconName: "skip-forward"; what: "The next track"; keys: Hotkeys.of("next-track"); onClicked: root.player.next() }
                    Key { visible: root.mixes; checked: root.mixes && root.player.shuffle; sign: "shuffle"; what: checked ? "In any order" : "In their order"; onClicked: root.player.shuffle = !root.player.shuffle }
                    Key {
                        readonly property int state: root.loops ? root.player.loopState : MprisLoopState.None
                        visible: root.loops
                        checked: state !== MprisLoopState.None
                        sign: state === MprisLoopState.Track ? "repeat-1" : "repeat"
                        what: state === MprisLoopState.Track ? "Repeats the track" : state === MprisLoopState.Playlist ? "Repeats all" : "Repeats nothing"
                        onClicked: root.player.loopState = state === MprisLoopState.None ? MprisLoopState.Playlist : state === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                    }
                }
                Line {
                    visible: root.loud
                    anchors.right: parent.right
                    width: 128
                    iconName: now > 0 ? "volume-2" : "volume-x"
                    to: 1
                    stepSize: 0.05
                    wheelEnabled: true
                    now: root.loud ? root.player.volume : 0
                    Accessible.name: "Volume of the player"
                    onMoved: root.player.volume = value
                }
            }

            Segmented {
                readonly property var players: Mpris.players.values
                readonly property int most: Math.floor(42 / Math.max(1, players.length))
                visible: players.length > 1
                model: visible ? players.map(p => ({ text: p.identity.length > most ? p.identity.slice(0, most - 1) + "…" : p.identity, icon: p.isPlaying ? "play" : "" })) : []
                currentIndex: Math.max(0, players.indexOf(root.player))
                onActivated: index => {
                    Music.choose(players[index])
                    currentIndex = Qt.binding(() => Math.max(0, players.indexOf(root.player)))
                }
            }
        }
    }

    /// A button with a sign, one of the design system or one of ours (Glyph), and its name
    component Key: IconButton {
        id: key
        property string sign
        property string what
        property string keys
        Accessible.name: what
        Glyph { visible: key.sign !== ""; anchors.centerIn: parent; name: key.sign; color: key.checked ? Theme.accentText : key.hovered ? Theme.text : Theme.textMuted }
        Hint { of: key; text: key.what; keys: key.keys }
    }

    /// A line that follows the player, but not while somebody pulls it
    component Line: Slider {
        id: line
        property real now: 0
        /// Let go, or the arrow keys rest
        signal chosen(real value)
        valueText: ""
        Binding on value { value: line.now; when: !line.pressed && !rests.running; restoreMode: Binding.RestoreNone }
        onMoved: if (!pressed) rests.restart()
        onPressedChanged: if (!pressed) line.chosen(line.value)
        Timer { id: rests; interval: 300; onTriggered: line.chosen(line.value) }
    }
}
