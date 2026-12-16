// The plate of the current theme behind everything, on every screen. When the plate changes, the
// new one fades in over the old (motion.md); while something covers the desktop (the lock screen,
// the theme picker) it changes at once. The clock of the desktop
// stands on it (DesktopClock), and the lens (Lens): on a plate that carries no ring of its own the
// plate is brighter inside its circle. The plates of the gods are drawn with their ring.
//
// Left of the first desktop lies Desktop 0 (Desks, DeskZero). When a screen shows it, the picture
// of the god glides out to the right and the desktop of the assistant in from the left, at the
// pace and on the curve Hyprland glides the windows (shell/hypr/hyprland.lua), so the desktop
// seems to go on to the left. The guest theme of that desktop has no picture: the god's stays.
import QtQuick
import Quickshell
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
        // Desktop 0 has keys of its own: while the pointer is on it and no window is, it has the
        // keyboard like any window; typed into, it holds it until the field lets go
        WlrLayershell.keyboardFocus: !window.zero ? WlrKeyboardFocus.None
            : zeroDesk.typing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.background

        /// The picture the theme wants, and the next one when it changed during a fade
        readonly property url wanted: Theme.wallpaper()
        property url next: ""
        /// The screen in its pixels: the picture is decoded no larger than it is seen. The lock
        /// screen asks for the same size and shares it (Lock)
        readonly property size pixels: Qt.size(Math.ceil(modelData.width * modelData.devicePixelRatio),
            Math.ceil(modelData.height * modelData.devicePixelRatio))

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

        onWantedChanged: if (!Desks.atZero) change(wanted)

        /// This screen shows Desktop 0, and how far the picture has made room for it (0 to 1)
        readonly property bool zero: Desks.zeroOn(modelData)
        property real aside: zero ? 1 : 0
        Behavior on aside {
            // "workspaces" and its curve "wind" of Hyprland
            NumberAnimation { duration: Theme.reducedMotion ? 1 : 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.9, 0.1, 1, 1, 1] }
        }

        Item {
            id: god
            x: window.aside * window.width
            width: window.width
            height: window.height
            // Out of sight behind Desktop 0 it is not drawn at all: every frame of the desk would
            // draw the whole picture again
            visible: window.aside < 1

            Image {
                id: base
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                sourceSize: window.pixels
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
                sourceSize: window.pixels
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
                area: god
                source: base.source
                visible: !!Theme.aboutPlate && !Theme.aboutPlate.light && base.status === Image.Ready
                // It steps back while a new plate fades in, and comes back on it
                opacity: incoming.visible ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.durSlow } }
                value: widgets.item ? widgets.item.job : -1
                title: widgets.item && widgets.item.job >= 0 ? widgets.item.jobTitle : ""
                text: widgets.item && widgets.item.job >= 0 ? widgets.item.jobText : ""
            }

            // Over the picture
            DesktopClock {
                anchors.fill: parent
                screen: window.modelData
            }
            // The widgets on their grid, clear of the top bar and the dock: on the first screen
            // only, as there is one layout and one way to arrange it
            Loader {
                id: widgets
                anchors.fill: parent
                anchors.topMargin: Theme.barHeight + Theme.space4
                anchors.bottomMargin: Theme.space7
                anchors.leftMargin: Theme.space4
                anchors.rightMargin: Theme.space4
                active: window.modelData === Quickshell.screens[0]
                sourceComponent: DeskWidgets { backdrop: base.source; backdropArea: god }
            }
        }

        DeskZero {
            id: zeroDesk
            x: (window.aside - 1) * window.width
            width: window.width
            height: window.height
            visible: window.aside > 0
            active: window.zero
        }
    }
}
