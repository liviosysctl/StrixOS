// The announcer on the desktop: when someone says a line (ApStage) and Aperture's sheet is not up,
// the speaker comes down at the top left of the screen, the line is written beside it while it
// is spoken, and both go again; when another speaks next, the first goes up and the next comes
// down. Whoever hangs there looks straight out of the screen at who sits before it, not at the
// pointer. Nothing here takes the pointer or the keyboard.
//
// Who hangs there is the loudspeaker of the house (ApUnit3D); with models of Livio's own
// (ApertureAssets) it is GLaDOS for her lines and the core for everyone else.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    property string gladosModel: ""
    property string coreModel: ""
    /// The claw and the turret it carries down when the turrets speak (ApClaw3D)
    property string clawModel: ""
    property string turretModel: ""
    readonly property bool carried: hangs === "turrets" && clawModel !== "" && turretModel !== ""
    /// Atlas and P-body do not hang: they walk into the screen from below at its lower left,
    /// stand there facing him while their line is written, and walk out the way they came
    property string atlasModel: ""
    property string pbodyModel: ""
    function walks(who) { return (who === "atlas" && atlasModel !== "") || (who === "pbody" && pbodyModel !== "") }
    readonly property bool walker: walks(kept)
    /// The names of who speaks, by channel (ApModel.names)
    property var names: ({})

    readonly property var said: ApStage.caption
    readonly property bool on: said !== null && !Desks.apertureOpen
    /// Who should hang there, and who does. Every voice is a figure of its own: one is pulled
    /// up before the next is let down, and the hydraulics are heard when one moves
    readonly property string want: on ? said.who : ""
    property string kept: ""
    /// Who hangs at the top, or is the next to: its figure is made while the one before it (a
    /// walker) still leaves, and while the gong is heard
    readonly property string hangs: kept !== "" && !root.walker ? kept : want !== "" && !walks(want) ? want : ""
    /// What is written beside the one who hangs
    property var line: null
    onSaidChanged: if (said && said.who === kept) line = said
    /// How far it has come down, and whether it is on its way down or hangs
    property real down: 0
    property bool lowered: false
    /// The same of who hangs: `down` is that of a walker while one is there
    readonly property real hung: root.walker ? 0 : down
    readonly property bool her: hangs === "glados" && gladosModel !== ""
    // A moment later, so a gong is heard before the hanger
    // When the sheet comes down it takes over at once: who hangs here goes up without waiting
    onWantChanged: { turn.interval = Desks.apertureOpen ? 0 : ApStage.patience(); turn.restart() }
    Timer { id: turn; onTriggered: root.change() }
    function change() {
        if (want === kept) {
            // It was on its way up and is wanted after all
            if (hoist.running) { hoist.stop(); lowered = true; letDown.from = down; letDown.start() }
            return
        }
        letDown.stop()
        if (down <= 0.01) arrive()
        else if (!hoist.running) {
            // Heard only when it leaves for good: the next would come down into the sound,
            // and so would the sheet where that takes over
            if (want === "" && !Desks.apertureOpen && !root.walker) ApStage.sound("raise")
            lowered = false
            hoist.from = down
            hoist.start()
        }
    }
    function arrive() {
        kept = want
        if (want === "") { line = null; lowered = false; return }
        line = said
        // A walker brings its own steps, no hydraulics
        if (!walks(want)) ApStage.sound("lower")
        lowered = true
        letDown.from = 0
        letDown.start()
    }
    // GLaDOS takes her own time to go up (ApGlados); a core follows `down`
    // and both go fast when the sheet takes over
    // A walker needs the time to walk out before the next comes
    NumberAnimation { id: hoist; target: root; property: "down"; to: 0; duration: ApStyle.ms(Desks.apertureOpen ? 300 : root.walker ? 1800 : root.her ? 820 : 600); easing.type: Easing.InCubic; onFinished: root.arrive() }
    NumberAnimation { id: letDown; target: root; property: "down"; to: 1; duration: ApStyle.ms(900); easing.type: Easing.BezierSpline; easing.bezierCurve: ApStyle.lowering }

    PanelWindow {
        id: win
        visible: root.hangs !== ""
        screen: Desks.apertureScreen
        WlrLayershell.namespace: "strix-announcer"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        implicitWidth: unit * 1040
        // High enough for GLaDOS to turn and lean without an edge cutting her off
        implicitHeight: unit * 640
        color: "transparent"
        mask: Region {}

        // A step of the sheet's measure, on this screen
        readonly property real unit: (screen ? screen.height : 1080) / 1080

        Loader {
            id: figure
            x: win.unit * (root.her ? 0 : 10)
            width: win.unit * (root.her ? 330 : root.carried ? 240 : 210)
            height: win.unit * (root.her ? 360 : root.carried ? 380 : 270)
            active: win.visible
            source: Qt.resolvedUrl(root.her ? "ApGlados.qml" : root.carried ? "ApClaw3D.qml" : root.coreModel !== "" ? "ApCore3D.qml" : "ApUnit3D.qml")
            onLoaded: {
                if (root.her) { item.down = false; item.model = root.gladosModel; item.front = true; item.roomRight = win.unit * 240; item.roomBottom = win.unit * 260 }
                // Seen straight from the front the claw is only a narrow column: the turret turns a
                // little towards the screen's middle, so it faces him and the claw shows its arms
                else if (root.carried) { item.model = root.clawModel; item.turret = root.turretModel; item.lookX = 1 }
                else if (root.coreModel !== "") { item.model = root.coreModel; item.front = true }
            }
            // GLaDOS comes down by herself (ApGlados), once her figure is there
            Binding { target: figure.item; property: "down"; value: root.her ? root.kept === "glados" && root.lowered && figure.item.ready : root.hung; when: figure.status === Loader.Ready }
            // (up again before the window goes: `hoist`)
            Binding { target: figure.item; property: "riseTime"; value: Desks.apertureOpen ? 280 : 800; when: figure.status === Loader.Ready && root.her }
            Binding { target: figure.item; property: "tint"; value: ApStyle.eye(root.hangs === "" ? "glados" : root.hangs); when: figure.status === Loader.Ready && !root.her }
            Binding { target: figure.item; property: "speaking"; value: ApStage.speaking; when: figure.status === Loader.Ready && !root.her }
            Binding { target: figure.item; property: "who"; value: root.hangs; when: figure.status === Loader.Ready && !root.her && root.coreModel !== "" }
            Connections { target: figure.item; ignoreUnknownSignals: true; function onMoved(kind, size) { ApMotors.moved(root.hangs, kind, size, ApStage.speaking) } }
            Binding { target: figure.item; property: "mode"; value: ApStage.speaking ? "speaking" : "idle"; when: figure.status === Loader.Ready && root.her }
        }
        // The line comes after its speaker: once the figure has stopped (nine tenths of its way
        // down) the plate opens from its left edge; it goes with the figure when that goes up
        Item {
            id: reveal
            property real open: (root.lowered && root.hung >= 0.9) || (!root.lowered && root.hung > 0.3) ? 1 : 0
            Behavior on open { NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutCubic } }
            x: figure.x + figure.width - win.unit * 6
            y: win.unit * (root.her ? 150 : root.carried ? 170 : 96)
            width: (win.width - x - win.unit * 30) * open
            height: plate.height
            clip: true
            opacity: root.lowered ? 1 : Math.max(0, Math.min(1, root.hung))
            ApCaption {
                id: plate
                width: win.width - reveal.x - win.unit * 30
                who: root.line ? (root.names[root.line.who] || root.line.who) : ""
                tint: ApStyle.eye(root.line ? root.line.who : "glados")
                text: root.line ? root.line.text : ""
                // What was said stands whole while its speaker goes
                typed: root.line === root.said ? ApStage.typed : text.length
                speaking: ApStage.speaking && root.line === root.said
            }
        }
    }

    // ------------------------------------------------------------------ Who walks in
    PanelWindow {
        id: floor
        visible: root.walker || (walker.item !== null && !walker.item.away)
        screen: Desks.apertureScreen
        WlrLayershell.namespace: "strix-announcer-floor"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors { bottom: true; left: true }
        implicitWidth: unit * 1240
        implicitHeight: unit * 560
        color: "transparent"
        mask: Region {}

        readonly property real unit: (screen ? screen.height : 1080) / 1080
        /// Who stands there now, or walks out: kept until it is out of sight
        property string who: ""
        Connections { target: root; function onKeptChanged() { floor.next() } }
        /// The next walks in only once the one before is out of sight, and is a figure of its own:
        /// the one before goes first, or its model would stay and speak the lines of the next
        function next() {
            if (walker.item && !walker.item.away) return
            const who = root.walker ? root.kept : ""
            if (who === floor.who) return
            floor.who = ""
            floor.who = who
        }

        Loader {
            id: walker
            // As high as four tenths of the screen, its feet a little above its lower edge
            x: floor.unit * 40
            width: floor.unit * 280
            height: floor.unit * 432
            y: floor.height - height - floor.unit * 30
            active: floor.who !== ""
            source: active ? Qt.resolvedUrl("ApBot3D.qml") : ""
            onLoaded: { item.who = floor.who; item.model = floor.who === "atlas" ? root.atlasModel : root.pbodyModel }
            Binding { target: walker.item; property: "here"; value: root.walker && root.kept === floor.who && root.lowered; when: walker.status === Loader.Ready }
            Binding { target: walker.item; property: "speaking"; value: ApStage.speaking && root.kept === floor.who; when: walker.status === Loader.Ready }
            Connections {
                target: walker.item
                ignoreUnknownSignals: true
                function onArrivedChanged() { if (walker.item.arrived) ApStage.sound(floor.who + "-hello") }
                function onStepped() { ApStage.sound(floor.who + "-step") }
                function onMoved(kind, size) {
                    if (kind === "servo-m") ApStage.sound("bot-servo")
                    else ApMotors.moved(floor.who, kind, size, ApStage.speaking)
                }
                // (a moment later: this is the figure itself that says so, and it may be the one to go)
                function onAwayChanged() { Qt.callLater(floor.next) }
            }
        }
        // The line beside it, once it stands (or at once, if its figure cannot be shown)
        Item {
            id: floorLine
            property real open: walker.item && (walker.item.arrived || walker.item.broken) && root.walker && root.kept === floor.who ? 1 : 0
            Behavior on open { NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutCubic } }
            x: walker.x + walker.width
            y: walker.y + walker.height * 0.08
            width: (floor.width - x - floor.unit * 30) * open
            height: floorPlate.height
            clip: true
            ApCaption {
                id: floorPlate
                width: floor.width - floorLine.x - floor.unit * 30
                who: root.line && root.walker ? (root.names[root.line.who] || root.line.who) : ""
                tint: ApStyle.eye(root.line ? root.line.who : "glados")
                text: root.line && root.walker ? root.line.text : ""
                typed: root.line === root.said ? ApStage.typed : text.length
                speaking: ApStage.speaking && root.line === root.said
            }
        }
    }
}
