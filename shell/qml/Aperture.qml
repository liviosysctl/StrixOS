// Aperture: GLaDOS's sheet over the desktop. Super Page Up (or the mark in the bar) lets it come
// down from the top over the whole screen in front, and takes it back up; Escape does too. It
// changes no theme and no workspace: everything underneath stays.
//
// What it shows is one slide (ApSheet, in the look of ApStyle): GLaDOS with the line to ask her,
// the house as a building cut open, and notes with live data on a grid: the to-dos, the day, this
// machine, the facility, the staff, and the plates GLaDOS puts there herself (board_put). What it
// knows and where the notes stand is ApModel's.
//
// The keys of Aperture (Super Alt and a key, menu.toml) work while it is down: Hyprland is in its
// submap then (Desks).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Strix
import Strix.Shell

Scope {
    id: root

    readonly property bool open: Desks.apertureOpen

    ApModel { id: model; open: root.open; icons: root.figures + "icons" }

    // ================================================================== The stage
    // What the assistant shows arrives as cues (ApStage): strix-assistant writes them to this
    // file (desktop_show), and `qs ipc call aperture play <json>` plays some by hand.
    FileView {
        id: cues
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/aperture-stage.json"
        printErrors: false
        watchChanges: true
        property string seen: ""
        onFileChanged: reload()
        onLoaded: {
            let j
            try { j = JSON.parse(text()) } catch (e) { return }
            // Every list of cues has an id: one that was played is not played again
            if (!j || !j.id || String(j.id) === cues.seen) return
            const first = cues.seen === ""
            cues.seen = String(j.id)
            // What lay there when the shell started is old
            if (!first || (Date.now() - (Number(j.at) || 0)) < 10000) ApStage.play(j.cues)
        }
        onLoadFailed: cues.seen = "none"
    }
    // Settings › Sound switches the voice off
    Binding { target: ApVoice; property: "enabled"; value: Desktop.voice }
    Binding { target: ApStyle; property: "calm"; value: !Desktop.motion }
    // Nothing of the voices is loaded here: ApStage does it when a line is near (ApVoice.warm). The
    // figures go as soon as the sheet leaves
    Component.onCompleted: ApStage.wave = 0
    onOpenChanged: if (!open) ApStage.wave = 0
    Connections {
        target: ApStage
        // The closing ding and the voices and steps of Atlas and P-body are only the game's:
        // without them the announcement simply ends and the two are quiet
        function onSound(name) { if (!/^(chime-off|atlas-|pbody-|bot-|portal-|press$|land$)/.test(name) || Sounds.gameTakes[name]) Sounds.play(name) }
        function onMotor(name, level) { Sounds.play(name, level) }
        function onSheetWanted() { Desks.openAperture() }
    }
    // While the sheet is not up, who speaks comes down at the top left of the desktop
    ApAnnouncer {
        gladosModel: sheet.gladosModel
        coreModel: sheet.coreModel
        clawModel: sheet.clawModel
        turretModel: sheet.turretModel
        atlasModel: atlasFigure.text() !== "" ? "file://" + atlasFigure.path : ""
        pbodyModel: pbodyFigure.text() !== "" ? "file://" + pbodyFigure.path : ""
        names: model.names
    }
    Connections {
        target: Desks
        function onStaged(json) {
            let list
            try { list = JSON.parse(json) } catch (e) { return }
            ApStage.play(list)
        }
    }

    // ================================================================== The keys of Aperture
    // One the assistant added is told of at the foot of the sheet, with the way back
    Connections { target: model; function onKeyUndone(key) { Desks.undo(key) } }
    Connections {
        target: Desks
        function onAdded(key) { model.addedKey = key }
        function onPressed(key) {
            if (!root.open) return
            const arg = key.arg || ""
            if (key.act === "ask") {
                sheet.ask()
                if (arg !== "") model.say(arg)
            } else if (key.act === "open") {
                const order = model.shown.slice().sort((a, b) => a.y - b.y || a.x - b.x)
                const t = order[parseInt(arg) - 1]
                if (t) model.expanded = t.id
            } else if (key.act === "back") {
                if (!sheet.back()) Desks.apertureOpen = false
            } else if (key.act === "question") { if (model.pending.length > 0) model.decide(true) }
            else if (key.act === "replay") model.load()
        }
    }

    // ================================================================== The sheet
    Presence { id: presence; open: root.open; duration: ApStyle.ms(450); leaveDuration: Theme.durBase }
    /// How far the sheet has come down: on the curve of the figures' hydraulics (ApStyle.lowering)
    property real drop: root.open ? 1 : 0
    Behavior on drop {
        NumberAnimation {
            duration: ApStyle.ms(root.open ? 450 : Theme.durBase)
            easing.type: root.open ? Easing.BezierSpline : Easing.InCubic
            easing.bezierCurve: ApStyle.lowering
        }
    }

    // The figures come once the sheet stands, one after the other, so it comes down without a
    // stall (ApStage.wave, ApGhost); they go when it has gone, and leave the graphics card free
    // (ApStage.wave starts at nothing: see Component.onCompleted above)
    Timer {
        id: waves
        interval: 320
        repeat: true
        running: root.open && root.drop >= 0.999 && ApStage.wave < 4
        onTriggered: ApStage.wave += 1
    }
    // They go as soon as the sheet starts to leave, while its window is still shown: Qt Quick 3D
    // crashes when a texture drawn from an item is made or destroyed in a hidden window
    // (onOpenChanged above)
    Connections {
        target: presence
        function onPresentChanged() { if (!presence.present) ApStage.wave = 0 }
    }

    HyprlandFocusGrab {
        windows: [overlay]
        active: root.open
        onCleared: Desks.apertureOpen = false
    }

    PanelWindow {
        id: overlay
        visible: presence.present
        // The screen in front when it comes down
        screen: Desks.apertureScreen
        WlrLayershell.namespace: "strix-aperture"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        Shortcut {
            sequence: "Escape"
            enabled: root.open
            onActivated: { if (!sheet.back()) Desks.apertureOpen = false }
        }

        ApSheet {
            id: sheet
            width: parent.width
            height: parent.height
            // It comes down from above the screen and stops at its top: the swing past the end of
            // the curve is not seen
            y: -height * (1 - Math.min(1, root.drop))
            arrived: root.drop >= 0.999
            ap: model
            machine: (Quickshell.env("HOSTNAME") || hostname.text().trim()).toUpperCase()
            gladosModel: figure.text() !== "" ? "file://" + figure.path : ""
            coreModel: coreFigure.text() !== "" ? "file://" + coreFigure.path : ""
            turretModel: turretFigure.text() !== "" ? "file://" + turretFigure.path : ""
            clawModel: clawFigure.text() !== "" ? "file://" + clawFigure.path : ""
            onCloseRequested: Desks.apertureOpen = false
        }
        // The line to ask GLaDOS has the keyboard when the sheet is down: what is typed goes to her
        Connections {
            target: root
            function onOpenChanged() { if (root.open) sheet.ask() }
        }
    }
    FileView { id: hostname; path: "/etc/hostname"; printErrors: false }
    // The figures in three dimensions, where import.sh of ApertureAssets put them; they are not
    // part of StrixOS
    readonly property string figures: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/"
    FileView { id: figure; path: root.figures + "glados/Glados.qml"; printErrors: false }
    FileView { id: coreFigure; path: root.figures + "core/Core.qml"; printErrors: false }
    FileView { id: turretFigure; path: root.figures + "turret/Turret.qml"; printErrors: false }
    FileView { id: clawFigure; path: root.figures + "claw/Claw.qml"; printErrors: false }
    FileView { id: atlasFigure; path: root.figures + "atlas/Atlas.qml"; printErrors: false }
    FileView { id: pbodyFigure; path: root.figures + "pbody/Pbody.qml"; printErrors: false }
}
