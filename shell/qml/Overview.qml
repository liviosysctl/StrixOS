// The overview (Super O): every workspace of the screen with the focus as a small plate of the
// god, the windows on it where they stand, each with a picture of what it shows. A click on a
// workspace goes there, a click on a window goes to it, a window dragged onto another workspace
// moves there. The arrows choose a workspace, Enter goes, 1 to 0 go at once, Esc closes.
// There is always one empty workspace more to drag a window onto.
// Built only while open: the pictures of the windows are taken once when it opens.
// ipc: overview toggle.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Strix

Scope {
    id: root

    property bool open: false
    /// The workspace marked with the arrows
    property int selected: 1
    /// The workspace a dragged window is over, 0 when none
    property int dragOver: 0

    readonly property var monitor: Hyprland.focusedMonitor
    /// The workspaces on that screen, 1 to the last used one and one more, at most 10
    readonly property int count: {
        const used = Hyprland.workspaces.values
            .filter(w => Desks.number(w.id) > 0 && w.monitor === root.monitor && w.toplevels.values.length > 0)
            .map(w => Desks.number(w.id))
        const active = root.monitor && root.monitor.activeWorkspace ? Desks.number(root.monitor.activeWorkspace.id) : 1
        return Math.min(10, Math.max(active, ...used, 0) + 1)
    }

    function show() {
        Hyprland.refreshToplevels()
        Hyprland.refreshWorkspaces()
        root.selected = root.monitor && root.monitor.activeWorkspace ? Math.max(1, Desks.number(root.monitor.activeWorkspace.id)) : 1
        root.open = true
    }

    function go(number) {
        root.open = false
        Desks.go(number)
    }

    function moveWindow(window, number) {
        const id = Desks.workspace(number)
        if (!window || !window.workspace || window.workspace.id === id) return
        Hyprland.dispatch("hl.dsp.window.move({ workspace = " + id + ", window = \"address:0x" + window.address + "\", follow = false })")
        Hyprland.refreshToplevels()
    }

    IpcHandler {
        target: "overview"
        function toggle(): void { if (root.open) root.open = false; else root.show() }
        function isOpen(): bool { return root.open }
    }

    // Its window is only there while it is open, so Front learns from here how to open it
    Component.onCompleted: Front.offer("overview", () => root.show())

    Presence { id: presence; open: root.open; duration: Theme.durBase }

    LazyLoader {
        id: loader
        active: presence.present

        PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => root.monitor && s.name === root.monitor.name) || Quickshell.screens[0]
            WlrLayershell.namespace: "strix-overview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

            /// The screen in the coordinates Hyprland gives the windows
            readonly property real screenX: root.monitor ? root.monitor.x : 0
            readonly property real screenY: root.monitor ? root.monitor.y : 0
            readonly property real screenW: root.monitor ? root.monitor.width / root.monitor.scale : width
            readonly property real screenH: root.monitor ? root.monitor.height / root.monitor.scale : height
            readonly property int columns: Math.min(root.count, 5)
            // The fewer there are, the larger: with two of them the text in a window can be read
            readonly property real cardW: Math.min(width * (columns <= 2 ? 0.36 : columns === 3 ? 0.28 : 0.2), (width - 2 * Theme.space7 - (columns - 1) * Theme.space4) / columns)
            readonly property real cardH: cardW * screenH / screenW

            MouseArea { anchors.fill: parent; onClicked: root.open = false }

            WayOut {
                name: "overview"
                open: root.open
                windows: [win]
                first: keys
                onDismissed: root.open = false
            }

            Item {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) root.selected = root.selected % root.count + 1
                    else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) root.selected = (root.selected + root.count - 2) % root.count + 1
                    else if (event.key === Qt.Key_Down) root.selected = Math.min(root.count, root.selected + win.columns)
                    else if (event.key === Qt.Key_Up) root.selected = Math.max(1, root.selected - win.columns)
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.go(root.selected)
                    else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) root.go(event.key - Qt.Key_0)
                    else if (event.key === Qt.Key_0) root.go(10)
                    else return
                    event.accepted = true
                }
            }

            Grid {
                id: grid
                anchors.centerIn: parent
                columns: win.columns
                spacing: Theme.space4
                opacity: presence.shown

                Repeater {
                    model: root.count

                    Item {
                        id: card
                        required property int index
                        readonly property int number: index + 1
                        readonly property var workspace: Hyprland.workspaces.values.find(w => w.id === Desks.workspace(card.number)) || null
                        readonly property bool current: !!root.monitor && !!root.monitor.activeWorkspace && root.monitor.activeWorkspace.id === Desks.workspace(card.number)
                        readonly property bool marked: root.selected === card.number

                        width: win.cardW
                        height: win.cardH + Theme.space5

                        // The workspaces come in a wave from the one that is shown, each when it
                        // reaches it (motion.md); the one under the pointer shows its border
                        property real come: 1
                        opacity: come
                        scale: 0.92 + 0.08 * come
                        transform: Translate { y: Theme.space3 * (1 - card.come) }
                        SequentialAnimation {
                            id: coming
                            PropertyAction { target: card; property: "come"; value: 0 }
                            PauseAnimation { id: wait }
                            NumberAnimation { target: card; property: "come"; to: 1; duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        }
                        function arrive() {
                            if (!presence.open || Theme.reducedMotion) return
                            const from = root.monitor && root.monitor.activeWorkspace ? Desks.number(root.monitor.activeWorkspace.id) - 1 : 0
                            const dx = (card.index % win.columns - from % win.columns) * (win.cardW + Theme.space4)
                            const dy = (Math.floor(card.index / win.columns) - Math.floor(from / win.columns)) * (win.cardH + Theme.space5 + Theme.space4)
                            wait.duration = Math.hypot(dx, dy) / Theme.wave
                            coming.restart()
                        }
                        Connections {
                            target: presence
                            function onOpenChanged() { card.arrive() }
                        }
                        // Made as it opens: the change of `open` has passed already
                        Component.onCompleted: card.arrive()

                        // The plate: the god's picture, dim, as the desktop of this workspace
                        Rectangle {
                            id: plate
                            width: parent.width
                            height: win.cardH
                            // A small desktop: rounded as the plates of the desktop, a hair line of glass
                            radius: Theme.radiusLg
                            color: Theme.background
                            border.width: Theme.lineHair
                            border.color: root.dragOver === card.number ? Theme.accent : hover.hovered || card.marked ? Theme.alpha(Theme.text, 0.5) : Theme.glassEdge
                            clip: true
                            Behavior on border.color { ColorAnimation { duration: Theme.durFast } }

                            // The plate of the desktop, cut to the rounded corners
                            Image {
                                id: wall
                                anchors.fill: parent
                                anchors.margins: Theme.lineHair
                                source: Theme.wallpaper()
                                sourceSize.width: win.cardW * 2
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: 0.45
                                layer.enabled: true
                                layer.effect: MultiEffect { maskEnabled: true; maskSource: wallMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                            }
                            Rectangle { id: wallMask; width: wall.width; height: wall.height; radius: plate.radius - Theme.lineHair; visible: false; layer.enabled: true }

                            Repeater {
                                model: card.workspace ? card.workspace.toplevels.values : []

                                Rectangle {
                                    id: tile
                                    required property var modelData
                                    readonly property var at: modelData.lastIpcObject && modelData.lastIpcObject.at ? modelData.lastIpcObject.at : [win.screenX, win.screenY]
                                    readonly property var size: modelData.lastIpcObject && modelData.lastIpcObject.size ? modelData.lastIpcObject.size : [win.screenW / 2, win.screenH / 2]
                                    readonly property real ratio: win.cardW / win.screenW
                                    readonly property var entry: DesktopEntries.heuristicLookup(modelData.lastIpcObject ? modelData.lastIpcObject.class || "" : "")
                                    readonly property string symbol: Quickshell.iconPath(entry && entry.icon ? entry.icon : "", true)

                                    x: (at[0] - win.screenX) * ratio
                                    y: (at[1] - win.screenY) * ratio
                                    width: Math.max(Theme.space4, size[0] * ratio)
                                    height: Math.max(Theme.space4, size[1] * ratio)
                                    z: dragger.active ? 10 : 1
                                    radius: Theme.radiusSm
                                    color: Theme.surfaceRaised
                                    border.width: Theme.lineHair
                                    border.color: tileHover.hovered ? Theme.accent : Theme.border
                                    clip: true
                                    Behavior on border.color { ColorAnimation { duration: Theme.durFast } }

                                    // What the window shows, taken once
                                    ScreencopyView {
                                        anchors.fill: parent
                                        anchors.margins: Theme.lineHair
                                        captureSource: tile.modelData.wayland
                                        live: false
                                    }
                                    IconImage {
                                        anchors.centerIn: parent
                                        visible: tile.symbol !== ""
                                        implicitSize: Math.min(Theme.space6, tile.height * 0.5)
                                        source: tile.symbol
                                    }

                                    HoverHandler { id: tileHover; cursorShape: dragger.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
                                    function show() {
                                        root.open = false
                                        if (tile.modelData.wayland) tile.modelData.wayland.activate()
                                    }
                                    TapHandler { onTapped: tile.show() }
                                    Accessible.role: Accessible.Button
                                    Accessible.name: tile.modelData.title || "A window"
                                    Accessible.onPressAction: tile.show()
                                    // Dragged onto another workspace it moves there; let go elsewhere, it goes back
                                    DragHandler {
                                        id: dragger
                                        target: null
                                        /// The workspace under the pointer, 0 when none
                                        function over() {
                                            const p = tile.mapToItem(grid, centroid.position.x, centroid.position.y)
                                            const target = grid.childAt(p.x, p.y)
                                            return target && target.number ? target.number : 0
                                        }
                                        onActiveChanged: {
                                            if (active) return
                                            if (root.dragOver > 0) root.moveWindow(tile.modelData, root.dragOver)
                                            root.dragOver = 0
                                            ghost.visible = false
                                        }
                                        onCentroidChanged: if (active) {
                                            const p = tile.mapToItem(win.contentItem, centroid.position.x, centroid.position.y)
                                            ghost.x = p.x - ghost.width / 2
                                            ghost.y = p.y - ghost.height / 2
                                            ghost.source = tile.symbol
                                            ghost.visible = true
                                            root.dragOver = over()
                                        }
                                    }
                                }
                            }

                            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.go(card.number) }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Workspace " + card.number
                            Accessible.onPressAction: root.go(card.number)
                        }

                        // The number, and the accent stroke under the workspace that is shown
                        Label {
                            anchors { left: parent.left; top: plate.bottom; topMargin: Theme.space1 }
                            textStyle: "caption"
                            color: card.current || card.marked ? Theme.text : Theme.textMuted
                            text: card.number
                        }
                        Rectangle {
                            anchors { right: parent.right; top: plate.bottom; topMargin: Theme.space2 }
                            width: card.current ? Theme.space5 : 0
                            height: Theme.lineBold
                            radius: height / 2
                            color: Theme.accent
                            Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        }
                    }
                }
            }

            // The symbol of a window that is being dragged, under the pointer
            IconImage {
                id: ghost
                visible: false
                implicitSize: Theme.space6
                opacity: 0.9
                z: 100
            }
        }
    }
}
