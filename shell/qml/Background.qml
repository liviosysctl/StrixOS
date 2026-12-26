// The plate of the current theme behind everything, on every screen, in the light of the hour
// (SkyPlate). When the plate changes, the new one fades in over the old (motion.md); while something
// covers the desktop (the lock screen, the theme picker) it changes at once. It reaches the corners of the
// screen; in the middle of every side a stretch of the frame lies on it (Frame), under the clock of the
// desktop (DesktopClock) and the widgets.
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
        /// 1440, all of them) at its size or larger asks for the file as it is: one decoded picture
        /// of 14 MB then serves every screen and the lock screen (Lock)
        readonly property bool whole: Math.max(pixels.width / 2560, pixels.height / 1440) >= 1

        function change(picture) {
            if (picture.toString() === base.source.toString()) {
                // Back to what is there while another one was on its way
                window.next = fadeIn.running ? picture : ""
                if (!fadeIn.running && incoming.source.toString() !== picture.toString()) incoming.clear()
                return
            }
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

            SkyPlate {
                id: base
                anchors.fill: parent
                sourceSize: window.whole ? undefined : window.pixels
                Component.onCompleted: source = window.wanted
                // The new picture covers it until it shows the same
                onStatusChanged: if (status === Image.Ready && source.toString() === incoming.source.toString() && !fadeIn.running) incoming.clear()
            }

            // A new plate fades in over the old one, then takes its place
            SkyPlate {
                id: incoming
                anchors.fill: parent
                sourceSize: window.whole ? undefined : window.pixels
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

            Repeater {
                model: [Edges.Top, Edges.Right, Edges.Bottom, Edges.Left]
                Frame { required property int modelData; side: modelData }
            }

            // Over the picture
            DesktopClock {
                anchors.fill: parent
                screen: window.modelData
            }
            // The widgets on their grid, clear of the bar, the frame and the dock: every screen has its
            // grid and its part of the one layout (DeskBoard)
            DeskWidgets {
                anchors.fill: parent
                anchors.topMargin: Theme.barHeight + Theme.space3
                anchors.bottomMargin: Theme.space7
                anchors.leftMargin: Theme.space2 + Theme.space3
                anchors.rightMargin: Theme.space2 + Theme.space3
                screen: window.modelData
            }
        }
    }
}
