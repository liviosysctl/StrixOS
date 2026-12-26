// How far a track is, as a ruler (StrixUI), to be pulled where the player lets one jump. The clock of the track runs only
// while it plays and somebody can see it.
import QtQuick
import Strix

Item {
    id: root

    property var player: null
    property bool live: true
    readonly property real length: player && player.lengthSupported ? player.length : 0
    readonly property bool jumps: !!player && player.canSeek && player.positionSupported && length > 0
    property real dragged: -1
    readonly property real at: !player || length <= 0 ? 0 : dragged >= 0 ? dragged : Math.max(0, Math.min(1, player.position / length))

    function words(seconds) { const s = Math.max(0, Math.round(seconds)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

    visible: length > 0
    implicitWidth: 136
    implicitHeight: 34

    // The position moves by itself in the player; the shell is told only of jumps
    Timer { interval: 1000; running: root.live && !!root.player && root.player.isPlaying && root.length > 0; repeat: true; triggeredOnStart: true; onTriggered: root.player.positionChanged() }

    Ruler {
        id: track
        width: parent.width
        height: 20
        high: root.at
        swell: touch.pressed ? 0.4 : touch.containsMouse ? 0.2 : 0
        Behavior on swell { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    MouseArea {
        id: touch
        enabled: root.jumps
        width: parent.width
        height: track.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        function share(x) { return Math.max(0, Math.min(1, x / width)) }
        onPressed: mouse => root.dragged = share(mouse.x)
        onPositionChanged: mouse => { if (pressed) root.dragged = share(mouse.x) }
        onReleased: { root.player.position = root.dragged * root.length; root.dragged = -1 }
        onCanceled: root.dragged = -1
    }
    Label { anchors.bottom: parent.bottom; text: root.words(root.at * root.length); textStyle: "micro"; color: Theme.textMuted }
    Label { anchors { right: parent.right; bottom: parent.bottom } text: root.words(root.length); textStyle: "micro"; color: Theme.textMuted }
}
