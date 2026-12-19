// GLaDOS's own cursor (roadmap no. 11): when she points at something on the desktop, or acts on
// it, a second pointer in the accent of the theme glides there with a label; while she waits for
// Livio's yes it breathes. strix-assistant writes where it is to
// $XDG_RUNTIME_DIR/strix/glados-cursor.json (packages/assistant/src/desktop.rs), in the layout
// pixels of Hyprland. It never takes a click: the layer lets everything through, and Livio's own
// pointer is never moved. It goes by itself after a while unless it asks.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property real px: 0
    property real py: 0
    property string label: ""
    property bool asks: false
    property bool shown: false

    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/glados-cursor.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let c
            try { c = JSON.parse(text()) } catch (e) { return }
            if (c.hidden || c.x === undefined) { root.shown = false; return }
            root.px = c.x
            root.py = c.y
            root.label = c.label || ""
            root.asks = !!c.asks
            root.shown = true
            away.restart()
        }
    }
    Timer { id: away; interval: 9000; onTriggered: if (!root.asks) root.shown = false }

    Presence { id: presence; open: root.shown; leaveDuration: Theme.durBase }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property real lx: root.px - modelData.x
            readonly property real ly: root.py - modelData.y
            readonly property bool here: lx >= 0 && ly >= 0 && lx < modelData.width && ly < modelData.height
            visible: presence.present && here
            WlrLayershell.namespace: "strix-glados-cursor"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}

            Item {
                id: pointer
                x: win.lx
                y: win.ly
                opacity: presence.shown
                Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

                // The arrow, its tip on the point
                Canvas {
                    id: arrow
                    width: 22
                    height: 28
                    onPaint: {
                        const g = getContext("2d")
                        g.reset()
                        g.beginPath()
                        g.moveTo(1, 1); g.lineTo(1, 24); g.lineTo(7, 18); g.lineTo(12, 27)
                        g.lineTo(16, 25); g.lineTo(11, 16); g.lineTo(20, 16); g.closePath()
                        g.fillStyle = Theme.accent
                        g.fill()
                        g.lineWidth = 1.5
                        g.strokeStyle = Theme.accentText
                        g.stroke()
                    }
                    Connections { target: Theme; function onAccentChanged() { arrow.requestPaint() } }
                }

                // While it asks, a ring breathes around the tip
                Rectangle {
                    visible: root.asks
                    width: 36; height: 36; radius: 18
                    x: -18; y: -18
                    color: "transparent"
                    border.color: Theme.accent
                    border.width: 2
                    SequentialAnimation on scale {
                        running: root.asks && win.visible
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.7; to: 1.15; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.15; to: 0.7; duration: 900; easing.type: Easing.InOutSine }
                    }
                }

                Rectangle {
                    visible: root.label !== ""
                    x: 22
                    y: 22
                    width: name.width + 2 * Theme.space2
                    height: name.implicitHeight + Theme.space2
                    radius: height / 2
                    color: Theme.accent
                    Label {
                        id: name
                        anchors.centerIn: parent
                        textStyle: "caption"
                        color: Theme.accentText
                        text: (root.asks ? "GLaDOS asks: " : "GLaDOS: ") + root.label
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 420)
                    }
                }
            }
        }
    }
}
