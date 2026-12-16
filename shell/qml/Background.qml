// The plate of the current theme behind everything, on every screen. When the theme changes, the
// new plate grows as a circle from the middle of the screen (motion.md); while something covers
// the desktop (the lock screen, the theme picker) it changes at once. The clock of the desktop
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
    /// Change without the reveal: nobody sees the desktop right now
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

        /// The picture the theme wants, and the next one when it changed during a reveal
        readonly property url wanted: Theme.wallpaper()
        property url next: ""
        /// The screen in its pixels: the picture is decoded no larger than it is seen. The lock
        /// screen asks for the same size and shares it (Lock)
        readonly property size pixels: Qt.size(Math.ceil(modelData.width * modelData.devicePixelRatio),
            Math.ceil(modelData.height * modelData.devicePixelRatio))

        function change(picture) {
            if (picture.toString() === base.source.toString()) return
            if (root.quiet) {
                reveal.clear()
                base.source = picture
                return
            }
            if (reveal.busy) {
                window.next = picture
                return
            }
            reveal.play(Qt.point(width / 2, height / 2), picture)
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
                // The grown circle covers everything until the picture below shows the same
                onStatusChanged: if (status === Image.Ready && source.toString() === reveal.source.toString() && !reveal.busy) reveal.clear()
            }

            // The plates of the gods carry their ring in the picture; every other plate gets the lens
            // It is the status line of the desktop: a running timer of the widgets draws on its edge
            Lens {
                area: god
                source: base.source
                visible: !!Theme.aboutPlate && !Theme.aboutPlate.light && base.status === Image.Ready
                value: widgets.item ? widgets.item.job : -1
                title: widgets.item && widgets.item.job >= 0 ? widgets.item.jobTitle : ""
                text: widgets.item && widgets.item.job >= 0 ? widgets.item.jobText : ""
            }

            CircleReveal {
                id: reveal
                anchors.fill: parent
                z: 1
                sourceSize: window.pixels
                onFinished: {
                    base.source = reveal.source
                    if (base.status === Image.Ready) reveal.clear()
                    if (window.next.toString() !== "") {
                        const picture = window.next
                        window.next = ""
                        window.change(picture)
                    }
                }
            }

            // Over the picture, under the circle of a new one, which takes it along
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
