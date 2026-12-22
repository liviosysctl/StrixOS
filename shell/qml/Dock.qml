// The dock (EdgeDock in StrixUI): part of the bottom edge, for what the bar does not have. At rest
// a thin tab with a short line in the accent; when the pointer reaches it, it rises, and sinks
// back a moment after the pointer left.
// Tools, one click instead of a key: a screenshot of a region, one to draw on, the text of a
// region, a recording of a region (red while one runs, a click stops it), the colour picker; the clipboard history and the theme picker;
// the night light, in the accent while it is on.
// Then what is playing, the only place for it: play or pause, and the title, which opens the
// media player above it, with the sound as bars on top (Spectrum). The player is one of Popups, which folds it back, and while it is
// open the dock stays out.
// ipc: dock open media, dock close.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Strix

Scope {
    id: root

    /// The top bar: it knows whether a recording runs
    required property var bar

    /// The media player is open
    readonly property bool open: Popups.current === "media"

    function close() { if (root.open) Popups.close() }

    /// Runs a tool and folds back what is open
    function run(command) {
        Popups.close()
        Quickshell.execDetached(command)
    }

    IpcHandler {
        target: "dock"
        function open(panel: string): void {
            if (panel === "media" && root.player) Popups.show("media", Popups.here())
        }
        function close(): void { root.close() }
        function isOpen(): bool { return root.open }
    }

    // ---------------------------------------------------------------- the night light
    // strix-nightlight, read whenever a dock rises: it also changes elsewhere
    property bool night: false
    Process {
        id: readNight
        command: ["strix-nightlight", "state"]
        stdout: StdioCollector { onStreamFinished: root.night = text.trim() === "on" }
    }

    // ---------------------------------------------------------------- what is playing
    // The player that plays, else the last one that did, else the first
    property var lastPlayer: null
    readonly property var player: {
        const players = Mpris.players.values
        return players.find(p => p.isPlaying)
            || (players.includes(root.lastPlayer) ? root.lastPlayer : null)
            || players[0] || null
    }
    onPlayerChanged: {
        if (!root.player) root.close()
        else if (root.player.isPlaying) root.lastPlayer = root.player
    }
    // MPRIS sends the position only on a seek: ask for it every second while the player is open
    Timer {
        interval: 1000
        repeat: true
        running: root.open && !!root.player && root.player.isPlaying
        onTriggered: root.player.positionChanged()
    }

    // ---------------------------------------------------------------- one dock per screen
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property bool open: Popups.shows("media", modelData.name)

            // Out while the pointer is on it or the player is open, and a moment longer
            readonly property bool wanted: edgeHover.hovered || panelHover.hovered || open
            property bool out: false
            onWantedChanged: {
                if (wanted) { sink.stop(); out = true }
                else sink.restart()
            }
            onOutChanged: if (out) readNight.running = true
            Timer { id: sink; interval: 350; onTriggered: win.out = false }

            WlrLayershell.namespace: "strix-dock"
            WlrLayershell.layer: WlrLayer.Top
            // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
            WlrLayershell.keyboardFocus: win.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors.bottom: true
            implicitWidth: 640
            implicitHeight: dock.openHeight + Theme.space2 + 200
            color: "transparent"
            // Only the dock and its panel take the pointer; the rest of this window lets it through
            mask: Region {
                x: edge.x
                y: edge.y
                width: edge.width
                height: edge.height
                Region {
                    x: panelBox.x
                    y: panelBox.y
                    width: presence.present ? panelBox.width : 0
                    height: presence.present ? panelBox.height : 0
                }
            }

            Presence { id: presence; open: win.open; duration: Theme.durSlow }

            // The strip the pointer has to reach: the tab at rest, the whole dock and the gap up to
            // its panel once it is out. The dock is its child, so its symbols keep the hover. It is
            // the stage of the dock: a press runs along its symbols.
            Stage {
                id: edge
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: (win.out ? dock.openWidth : dock.restWidth) + 2 * Theme.space3
                height: win.out ? dock.openHeight + Theme.space2 : Theme.dockRest + Theme.lineHair
                HoverHandler { id: edgeHover }
                Keys.onPressed: event => Popups.key(event)

                EdgeDock {
                    id: dock
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    out: win.out

                    // Capture
                    Tool { iconName: "crop"; name: "Region screenshot"; onClicked: root.run(["strix-capture", "region"]) }
                    Tool { iconName: "pencil"; name: "Annotated screenshot"; onClicked: root.run(["strix-capture", "annotate"]) }
                    Tool { iconName: "type"; name: "Text from the screen"; onClicked: root.run(["strix-capture", "text"]) }
                    Tool {
                        iconName: "video"
                        name: root.bar.recording ? "Stop the recording" : "Record a region"
                        on: root.bar.recording
                        onClicked: root.run(["strix-capture", root.bar.recording ? "stop" : "record"])
                    }
                    Tool { iconName: "pipette"; name: "Colour picker"; onClicked: root.run(["strix-capture", "colour"]) }
                    Separator {}
                    // The surfaces of the shell that have only a key
                    Tool { iconName: "clipboard"; name: "Clipboard history"; onClicked: root.run(["qs", "-c", "strix", "ipc", "call", "clipboard", "toggle"]) }
                    Tool { iconName: "palette"; name: "Theme picker"; onClicked: root.run(["qs", "-c", "strix", "ipc", "call", "theme", "picker"]) }
                    Separator {}
                    // Switches
                    Tool {
                        iconName: "moon"
                        name: "Night light"
                        on: root.night
                        onClicked: {
                            root.night = !root.night
                            Sounds.switched(root.night)
                            Quickshell.execDetached(["strix-nightlight", root.night ? "on" : "off"])
                        }
                    }

                    Separator { visible: !!root.player }
                    Tool {
                        visible: !!root.player
                        iconName: root.player && root.player.isPlaying ? "pause" : "play"
                        name: root.player && root.player.isPlaying ? "Pause" : "Play"
                        enabled: !!root.player && root.player.canTogglePlaying
                        onClicked: root.player.togglePlaying()
                    }
                    Chip {
                        id: mediaButton
                        visible: !!root.player
                        plate: false
                        iconName: "music"
                        on: win.open
                        text: {
                            const title = !root.player ? "" : [root.player.trackTitle, root.player.trackArtist].filter(t => t).join("  ") || root.player.identity
                            return title.length > 32 ? title.slice(0, 31) + "…" : title
                        }
                        onClicked: Popups.toggle("media", win.modelData.name)
                        // The middle button plays or pauses, the wheel goes to the next or the last title
                        TapHandler {
                            acceptedButtons: Qt.MiddleButton
                            onTapped: if (root.player && root.player.canTogglePlaying) root.player.togglePlaying()
                        }
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse
                            onWheel: event => {
                                if (!root.player) return
                                if (event.angleDelta.y < 0 && root.player.canGoNext) root.player.next()
                                else if (event.angleDelta.y > 0 && root.player.canGoPrevious) root.player.previous()
                            }
                        }
                    }
                }
            }

            component Tool: Chip {
                id: tool
                property string name
                plate: false
                Hint { of: tool; text: tool.name; side: Edges.Top }
            }

            component Separator: Item {
                width: Theme.space1 + Theme.lineHair
                height: Theme.icon
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                Rectangle { anchors.centerIn: parent; width: Theme.lineHair; height: parent.height; color: Theme.border }
            }

            // ------------------------------------------------------------ the media player
            Item {
                id: panelBox

                /// The middle of the title in the window, where it stands once the dock is out
                readonly property real sourceX: (win.width - dock.openWidth) / 2 + Theme.space1 + mediaButton.x + mediaButton.width / 2

                visible: presence.present
                width: mediaPanel.width
                height: mediaPanel.height + sound.height
                x: Math.round(Math.max(0, Math.min(win.width - width, sourceX - width / 2)))
                y: win.height - dock.openHeight - Theme.space2 - height
                opacity: presence.shown
                // It grows out of the title and is cut in from there like an engraving
                layer.enabled: mediaCut.running
                layer.effect: mediaCut.effect
                Engrave { id: mediaCut; hold: Theme.durFast }
                Connections {
                    target: presence
                    function onOpenChanged() { if (presence.open) mediaCut.play(panelBox.sourceX - panelBox.x, panelBox.height) }
                }
                transform: Scale {
                    origin.x: panelBox.sourceX - panelBox.x
                    origin.y: panelBox.height + Theme.space2
                    xScale: 0.6 + 0.4 * presence.shown
                    yScale: 0.6 + 0.4 * presence.shown
                }
                HoverHandler { id: panelHover }
                // The keys go to Popups from the dock and from the player, whichever was clicked
                focus: true
                Keys.onPressed: event => Popups.key(event)
                /// The button that plays and pauses: Space and Enter are for it when the player opens,
                /// not for the tools of the dock beside it. The player of StrixUI does not name it
                property Item play: null
                Component.onCompleted: play = find(mediaPanel)
                function find(item) {
                    if (item.iconName === "play" || item.iconName === "pause") return item
                    for (const child of item.children) {
                        const found = find(child)
                        if (found) return found
                    }
                    return null
                }

                WayOut {
                    name: "media"
                    names: root.player ? ["media"] : []
                    open: win.open
                    windows: [win]
                    first: panelBox.play || panelBox
                    arrows: true
                    here: win.modelData.name === Popups.here()
                    onAsked: Popups.show("media", win.modelData.name)
                    onDismissed: Popups.leave(["media"], win.modelData.name)
                }

                // The sound as bars, standing on the player like hatching on a plate
                Visualizer {
                    id: sound
                    width: mediaPanel.width
                    height: Theme.space6
                    values: Spectrum.values
                }
                Binding { target: Spectrum; property: "forDock"; value: win.open; when: win.open }

                MediaPlayer {
                    id: mediaPanel
                    y: sound.height
                    width: implicitWidth
                    height: implicitHeight
                    title: root.player ? root.player.trackTitle : ""
                    artist: root.player ? root.player.trackArtist : ""
                    cover: root.player ? root.player.trackArtUrl : ""
                    playing: !!root.player && root.player.isPlaying
                    position: root.player && root.player.positionSupported ? root.player.position : 0
                    length: root.player && root.player.lengthSupported ? root.player.length : 0
                    onPrevious: if (root.player.canGoPrevious) root.player.previous()
                    onToggle: if (root.player.canTogglePlaying) root.player.togglePlaying()
                    onNext: if (root.player.canGoNext) root.player.next()
                }
            }
        }
    }
}
