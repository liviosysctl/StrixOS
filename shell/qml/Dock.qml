// The dock, for what the bar does not have. It rests in the frame and is not to be seen; when the pointer
// reaches the middle of the lower side it comes out of it (EdgePiece), and it sinks back a moment after
// the pointer left.
// Its tools (DockTool) do their thing at a click, instead of a key: a screenshot of a region, one to
// draw on, the text of a region, a recording of a region (in the accent while one runs, a click stops
// it), the colour picker; the clipboard history and the theme picker; the night light, in the accent
// while it is on. A right click opens the panel of a tool (DockPanel) or does its second thing.
// Then what is playing, the only place for it: play or pause, and the title, which opens the
// media player above it, with the sound as bars on top (Spectrum).
// The panels are among the Popups, one at a time, and while one is open the dock stays out.
// ipc: dock open NAME, dock close, dock isOpen.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Strix
import qs.widgets.read

Scope {
    id: root

    /// The top bar: it knows whether a recording runs
    required property var bar

    /// The panels its tools have (DockPanel), on every screen, and whether one of them is open
    property var panels: []
    readonly property bool open: root.panels.some(p => p.available && p.name === Popups.current)

    function close() { if (root.open) Popups.close() }

    /// Runs a tool and folds back what is open
    function run(command) {
        Popups.close()
        Quickshell.execDetached(command)
    }

    function theme(call) { root.run(["qs", "-c", "strix", "ipc", "call", "theme", call]) }
    // A plate is revealed before the wheel asks for the one after it
    Timer { id: plates; interval: 900 }

    IpcHandler {
        target: "dock"
        /// One of the panels of its tools, by name (DockPanel)
        function open(panel: string): void { if (root.panels.some(p => p.available && p.name === panel)) Popups.show(panel, Popups.here()) }
        function close(): void { root.close() }
        function isOpen(): bool { return root.open }
    }

    /// What is playing: the player that counts, or one that has nothing yet
    readonly property var player: Music.player || Mpris.players.values[0] || null

    // ---------------------------------------------------------------- one dock per screen
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            /// For its panels (DockPanel): the dock they stand on, and the one that opened last
            readonly property alias dock: dock
            property Item panel: null
            function adopt(panel) { root.panels = root.panels.filter(p => p !== panel).concat([panel]) }
            function forget(panel) { root.panels = root.panels.filter(p => p !== panel) }
            readonly property bool open: root.open && Popups.screen === modelData.name

            // Out while the pointer is on it or a panel is open, and a moment longer
            readonly property bool wanted: edgeHover.hovered || open || !!panel && panel.present && panel.hovered
            property bool out: false
            onWantedChanged: {
                if (wanted) { sink.stop(); out = true }
                else sink.restart()
            }
            onOutChanged: if (out) { NightLight.refresh(); Hotkeys.load() }
            Timer { id: sink; interval: 350; onTriggered: win.out = false }

            // The tools for the screen take a still of it, and the dock is not to be in it: it sinks
            // first, though the pointer is still on it
            function capture(mode) {
                Popups.close()
                win.out = false
                aside.mode = mode
                aside.restart()
            }
            Timer { id: aside; property string mode; interval: Theme.durBase + 60; onTriggered: root.run(["strix-capture", aside.mode]) }

            WlrLayershell.namespace: "strix-dock"
            WlrLayershell.layer: WlrLayer.Top
            // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
            WlrLayershell.keyboardFocus: win.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors.bottom: true
            // Room for the largest of its panels
            implicitWidth: 760
            implicitHeight: dock.openHeight + Theme.space2 + 480
            color: "transparent"
            // Only the dock and its panel take the pointer; the rest of this window lets it through
            mask: Region {
                x: edge.x
                y: edge.y
                width: edge.width
                height: edge.height
                Region {
                    x: win.panel ? win.panel.x : 0
                    y: win.panel ? win.panel.y : 0
                    width: win.panel && win.panel.present ? win.panel.width : 0
                    height: win.panel && win.panel.present ? win.panel.height : 0
                }
            }

            // The strip the pointer has to reach: as wide as the dock and as deep as the frame while it
            // rests, the whole dock and the gap up to its panel once it is out. The dock is its child, so
            // its symbols keep the hover. It is the stage of the dock: a press runs along its symbols.
            Stage {
                id: edge
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: dock.openWidth + 2 * Theme.space3
                height: win.out ? dock.openHeight + Theme.space2 : dock.frame
                HoverHandler { id: edgeHover }
                Keys.onPressed: event => Popups.key(event)

                EdgePiece {
                    id: dock
                    readonly property real openWidth: tools.implicitWidth + 2 * inset
                    readonly property real openHeight: reach
                    side: Edges.Bottom
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                    out: win.out
                    span: openWidth

                    // Opening, the symbols rise into place one after another
                    onOutChanged: {
                        if (!out || Theme.reducedMotion) return
                        const shown = Array.from(tools.children).filter(c => c.visible)
                        shown.forEach((c, i) => rise.createObject(dock, { target: c, delay: Theme.durFast + Math.min(i, 7) * Theme.stagger }).start())
                    }
                    Component {
                        id: rise
                        SequentialAnimation {
                            id: rising
                            property Item target
                            property int delay
                            PropertyAction { target: rising.target; property: "y"; value: Theme.space1 }
                            PauseAnimation { duration: rising.delay }
                            NumberAnimation { target: rising.target; property: "y"; to: 0; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring }
                            onFinished: rising.destroy()
                        }
                    }

                    Row {
                        id: tools
                        anchors.centerIn: parent
                        spacing: Theme.space1

                        // Capture
                        DockTool { id: cropTool; iconName: "crop"; name: "Region screenshot"; hotkey: "region-screenshot"; panel: "pictures"; more: "the last pictures"; onClicked: win.capture("region") }
                        DockTool { iconName: "pencil"; name: "Annotated screenshot"; hotkey: "annotate-screenshot"; more: "draw on the last picture"; onClicked: win.capture("annotate"); onSecond: root.run(["strix-capture", "draw", "last"]) }
                        DockTool { iconName: "type"; name: "Text from the screen"; hotkey: "text-from-screen"; more: "the text of the last picture"; onClicked: win.capture("text"); onSecond: root.run(["strix-capture", "read", "last"]) }
                        DockTool {
                            id: recordTool
                            iconName: "video"
                            name: root.bar.recording ? "Stop the recording" : "Record a region"
                            hotkey: "record-region"
                            panel: "recordings"
                            more: "sound and the last recordings"
                            on: root.bar.recording
                            onClicked: root.bar.recording ? root.run(["strix-capture", "stop"]) : win.capture("record")
                        }
                        DockTool { id: colourTool; iconName: "pipette"; name: "Colour picker"; hotkey: "colour-picker"; panel: "colours"; more: "the last colours"; onClicked: win.capture("colour") }
                        Separator {}
                        // The surfaces of the shell that have only a key
                        DockTool { iconName: "clipboard"; name: "Clipboard history"; hotkey: "clipboard-history"; onClicked: root.run(["qs", "-c", "strix", "ipc", "call", "clipboard", "toggle"]) }
                        DockTool {
                            iconName: "palette"
                            name: "Theme picker"
                            hotkey: "theme-picker"
                            more: "light or dark"
                            wheel: "the next plate"
                            onClicked: root.theme("picker")
                            onSecond: root.theme("variant")
                            onTurned: {
                                if (plates.running) return
                                plates.start()
                                root.theme("next")
                            }
                        }
                        Separator {}
                        // Switches
                        DockTool {
                            id: moon
                            iconName: "moon"
                            name: "Night light"
                            hotkey: "night-light"
                            on: NightLight.on
                            panel: "night"
                            more: "warmth and hours"
                            wheel: NightLight.on ? "warmer or cooler, " + NightLight.warmth + " K" : ""
                            onClicked: {
                                Sounds.switched(!NightLight.on)
                                NightLight.turn(!NightLight.on)
                            }
                            onTurned: by => NightLight.step(by)
                        }

                        Separator { visible: !!root.player }
                        DockTool {
                            visible: !!root.player
                            iconName: root.player && root.player.isPlaying ? "pause" : "play"
                            name: root.player && root.player.isPlaying ? "Pause" : "Play"
                            hotkey: "play"
                            enabled: !!root.player && root.player.canTogglePlaying
                            onClicked: root.player.togglePlaying()
                        }
                        DockTool {
                            id: title
                            visible: !!root.player
                            iconName: "music"
                            name: "What is playing"
                            more: Music.hasWindow ? "its window" : ""
                            wheel: root.player && (root.player.canGoNext || root.player.canGoPrevious) ? "the next or the last track" : ""
                            open: Popups.shows("media", win.modelData.name)
                            on: open
                            text: {
                                const title = !root.player ? "" : [root.player.trackTitle, root.player.trackArtist].filter(t => t).join("  ") || root.player.identity
                                return title.length > 32 ? title.slice(0, 31) + "…" : title
                            }
                            onClicked: Popups.toggle("media", win.modelData.name)
                            onSecond: { Popups.close(); Music.front() }
                            onTurned: by => {
                                if (by < 0 && root.player.canGoNext) root.player.next()
                                else if (by > 0 && root.player.canGoPrevious) root.player.previous()
                            }
                            // The middle button plays or pauses
                            TapHandler {
                                acceptedButtons: Qt.MiddleButton
                                onTapped: if (root.player && root.player.canTogglePlaying) root.player.togglePlaying()
                            }
                        }
                    }
                }
            }

            component Separator: Item {
                width: Theme.space1 + Theme.lineHair
                height: Theme.icon
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                Rectangle { anchors.centerIn: parent; width: Theme.lineHair; height: parent.height; color: Theme.border }
            }

            // ------------------------------------------------------------ the panels of the tools
            DockPanel { name: "pictures"; from: cropTool; PicturesPanel {} }
            DockPanel { name: "recordings"; from: recordTool; RecordingsPanel {} }
            DockPanel { name: "colours"; from: colourTool; ColourPanel {} }
            DockPanel { name: "night"; from: moon; NightPanel {} }
            DockPanel { name: "media"; from: title; available: !!root.player; DockPlayer { player: root.player } }
        }
    }
}
