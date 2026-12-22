// The plate of the current theme behind everything, on every screen. When the plate changes, the
// new one fades in over the old (motion.md); while something covers the desktop (the lock screen,
// the theme picker) it changes at once. The clock of the desktop
// stands on it (DesktopClock), and the lens (Lens): on a plate that carries no ring of its own the
// plate is brighter inside its circle. The plates of the gods are drawn with their ring. After two
// minutes without a key or the pointer on an empty desktop the lens looks back (Brow).
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix

Variants {
    id: root

    model: Quickshell.screens
    /// Change without the fade: nobody sees the desktop right now
    property bool quiet: false

    PanelWindow {
        id: window
        required property var modelData
        screen: modelData

        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "strix-wallpaper"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.background

        /// The picture the theme wants, and the next one when it changed during a fade
        readonly property url wanted: Theme.wallpaper()
        property url next: ""
        /// The screen in its pixels
        readonly property size pixels: Qt.size(Math.ceil(modelData.width * modelData.devicePixelRatio),
            Math.ceil(modelData.height * modelData.devicePixelRatio))
        /// The picture is decoded no larger than it is seen. A screen that shows a plate (2560 by
        /// 1440, all of them) at its size or larger asks for the file as it is: so does the lens,
        /// and one decoded picture of 14 MB serves them, every screen and the lock screen (Lock)
        readonly property bool whole: Math.max(pixels.width / 2560, pixels.height / 1440) >= 1

        /// No window on the workspace of this screen
        readonly property bool bare: {
            const monitor = Hyprland.monitorFor(modelData)
            const workspace = monitor ? monitor.activeWorkspace : null
            return !workspace || workspace.toplevels.values.length === 0
        }

        function change(picture) {
            if (picture.toString() === base.source.toString()) return
            if (root.quiet) {
                incoming.clear()
                base.source = picture
                return
            }
            if (incoming.busy) {
                window.next = picture
                return
            }
            incoming.source = picture
            if (incoming.status === Image.Ready) fadeIn.restart()
        }

        onWantedChanged: change(wanted)

        Item {
            id: god
            width: window.width
            height: window.height

            Image {
                id: base
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                sourceSize: window.whole ? undefined : window.pixels
                asynchronous: true
                Component.onCompleted: source = window.wanted
                // The new picture covers it until it shows the same
                onStatusChanged: if (status === Image.Ready && source.toString() === incoming.source.toString() && !fadeIn.running) incoming.clear()
            }

            // A new plate fades in over the old one, then takes its place
            Image {
                id: incoming
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                sourceSize: window.whole ? undefined : window.pixels
                asynchronous: true
                opacity: 0
                visible: source.toString() !== ""
                readonly property bool busy: source.toString() !== "" && (fadeIn.running || status === Image.Loading)
                function clear() {
                    fadeIn.stop()
                    opacity = 0
                    source = ""
                }
                onStatusChanged: if (status === Image.Ready && opacity === 0) fadeIn.restart()
                NumberAnimation {
                    id: fadeIn
                    target: incoming
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Theme.durReveal
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.easeInOut
                    onFinished: {
                        base.source = incoming.source
                        if (base.status === Image.Ready) incoming.clear()
                        if (window.next.toString() !== "") {
                            const picture = window.next
                            window.next = ""
                            window.change(picture)
                        }
                    }
                }
            }

            // The plates of the gods carry their ring in the picture; every other plate gets the lens
            // It is the status line of the desktop: a running timer of the widgets draws on its edge
            Lens {
                id: lens
                area: god
                source: base.source
                visible: !!Theme.aboutPlate && !Theme.aboutPlate.light && base.status === Image.Ready
                // It steps back while a new plate fades in, and comes back on it
                opacity: incoming.visible ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.durSlow } }
                value: DeskBoard.job
                title: DeskBoard.job >= 0 ? DeskBoard.jobTitle : ""
                text: DeskBoard.job >= 0 ? DeskBoard.jobText : ""

                // The compositor says once when the two minutes are over, nothing counts here
                IdleMonitor {
                    id: nobody
                    enabled: lens.visible && !lens.busy && !root.quiet && window.bare && !Theme.reducedMotion
                    timeout: 120
                    respectInhibitors: false
                }
                Brow { looks: nobody.isIdle }
            }

            // Over the picture
            DesktopClock {
                anchors.fill: parent
                screen: window.modelData
            }
            // The widgets on their grid, clear of the top bar and the dock: every screen has its
            // grid and its part of the one layout (DeskBoard)
            DeskWidgets {
                anchors.fill: parent
                anchors.topMargin: Theme.barHeight + Theme.space4
                anchors.bottomMargin: Theme.space7
                anchors.leftMargin: Theme.space4
                anchors.rightMargin: Theme.space4
                screen: window.modelData
                backdrop: base.source
                backdropArea: god
            }
        }
    }
}
