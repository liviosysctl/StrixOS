// GLaDOS's own cursor (roadmap no. 11): when she points at something on the desktop, or acts on
// it, a second pointer glides there: her own dart with her eye in it (ApDart, the same as on
// Aperture's sheet), and what she is doing beside it on smoked glass; while she waits for
// Livio's yes a ring breathes around it. strix-assistant writes where it is to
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

    Presence { id: presence; open: root.shown; leaveDuration: 260 }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property real lx: root.px - modelData.x
            readonly property real ly: root.py - modelData.y
            readonly property bool here: lx >= 0 && ly >= 0 && lx < modelData.width && ly < modelData.height
            visible: presence.present && here && !Play.active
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

                // Her dart with her eye in it, as on Aperture's sheet (ApDart), its tip on the point
                ApDart { unit: 1.15 }

                // While it asks for his yes, a ring of her amber breathes around the tip
                Rectangle {
                    visible: root.asks
                    width: 36; height: 36; radius: 18
                    x: -18; y: -18
                    color: "transparent"
                    border.color: ApStyle.eye("glados")
                    border.width: 2
                    SequentialAnimation on scale {
                        running: root.asks && win.visible
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.7; to: 1.15; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.15; to: 0.7; duration: 900; easing.type: Easing.InOutSine }
                    }
                }

                // What she is doing, on the smoked glass of a line she says, her amber at its edge
                Rectangle {
                    visible: root.label !== ""
                    x: 18
                    y: 22
                    width: name.width + 4 + 2 * 12
                    height: name.implicitHeight + 12
                    gradient: Gradient {
                        GradientStop { position: 0; color: ApStyle.alpha(ApStyle.smokeTop, 0.96) }
                        GradientStop { position: 1; color: ApStyle.alpha(ApStyle.smoke, 0.96) }
                    }
                    Rectangle { width: 4; height: parent.height; color: ApStyle.eye("glados") }
                    Text {
                        id: name
                        x: 4 + 12
                        anchors.verticalCenter: parent.verticalCenter
                        color: ApStyle.glass
                        font.family: ApStyle.sans
                        font.pixelSize: 15
                        text: (root.asks ? "Asks: " : "") + root.label
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 420)
                    }
                }
            }
        }
    }
}
