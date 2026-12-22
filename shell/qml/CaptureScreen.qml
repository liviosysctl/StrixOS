// One screen while something of it is chosen (Capture): its still, the shade around what would be
// taken, the glass at the pointer and, on the screen with the focus, the bar with the choices.
import QtQuick
import Strix

FocusScope {
    id: root

    required property var capture
    /// The screen, as Hyprland calls it
    required property string name
    /// It has the bar and the keys
    property bool here: false

    readonly property bool colour: capture.mode === "colour"
    /// How many pixels of the still one of the screen is
    readonly property real by: still.implicitWidth > 0 ? still.implicitWidth / width : 1
    readonly property var windows: capture.windows[name] || []

    // ---------------------------------------------------------------- what would be taken
    property point from
    property bool dragging: false
    property rect drawn
    /// The window chosen with the keys, -1 while the pointer chooses
    property int walked: -1
    readonly property int under: {
        if (!pointer.containsMouse || bar.over) return -1
        return windows.findIndex(w => pointer.mouseX >= w.x && pointer.mouseX < w.x + w.w && pointer.mouseY >= w.y && pointer.mouseY < w.y + w.h)
    }
    readonly property var window: walked >= 0 ? windows[walked] : under >= 0 ? windows[under] : null
    /// Cut to the screen, or null for nothing
    readonly property var box: {
        if (colour) return null
        const b = dragging ? { x: drawn.x, y: drawn.y, w: drawn.width, h: drawn.height } : window
        if (!b) return null
        const x = Math.max(0, b.x), y = Math.max(0, b.y)
        return { x: x, y: y, w: Math.min(width, b.x + b.w) - x, h: Math.min(height, b.y + b.h) - y }
    }

    function takeAll() { capture.take(name, { x: 0, y: 0, w: width, h: height, whole: true }, by) }
    function takeColour() {
        const x = Math.floor(pointer.mouseX * by), y = Math.floor(pointer.mouseY * by)
        capture.take(name, { x: x / by, y: y / by, w: 1 / by, h: 1 / by }, by)
    }

    // ---------------------------------------------------------------- the still
    Image {
        id: still
        anchors.fill: parent
        source: root.capture.stills + root.name + ".ppm"
        cache: false
        smooth: false
    }

    // The shade leaves out what would be taken
    Item {
        anchors.fill: parent
        visible: !root.colour && still.status === Image.Ready
        opacity: 0
        Component.onCompleted: opacity = 1
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        // With nothing under the pointer a click takes the whole screen; the others are shaded
        readonly property var hole: root.box || { x: 0, y: 0, w: root.width, h: pointer.containsMouse && !bar.over ? root.height : 0 }
        id: shade
        component Shade: Rectangle { color: Theme.alpha(Theme.scrim, 0.5) }
        Shade { width: parent.width; height: shade.hole.y }
        Shade { y: shade.hole.y + shade.hole.h; width: parent.width; height: parent.height - y }
        Shade { y: shade.hole.y; width: shade.hole.x; height: shade.hole.h }
        Shade { x: shade.hole.x + shade.hole.w; y: shade.hole.y; width: parent.width - x; height: shade.hole.h }
    }
    Rectangle {
        id: frame
        visible: root.box !== null
        x: root.box ? root.box.x - border.width : 0
        y: root.box ? root.box.y - border.width : 0
        width: root.box ? root.box.w + 2 * border.width : 0
        height: root.box ? root.box.h + 2 * border.width : 0
        color: "transparent"
        border { width: Theme.lineBold; color: Theme.focus }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        property point last
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) { root.capture.cancel(); return }
            root.walked = -1
            root.from = last = Qt.point(mouse.x, mouse.y)
        }
        onPositionChanged: mouse => {
            if (!pressed) { root.walked = -1; return }
            if (root.colour) return
            const to = Qt.point(Math.max(0, Math.min(root.width, mouse.x)), Math.max(0, Math.min(root.height, mouse.y)))
            if (!root.dragging && Math.hypot(to.x - root.from.x, to.y - root.from.y) < 4) return
            // Space held: the region moves with the pointer instead of growing
            if (root.dragging && root.moving) root.from = Qt.point(root.from.x + to.x - last.x, root.from.y + to.y - last.y)
            last = to
            root.dragging = true
            root.drawn = Qt.rect(Math.min(root.from.x, to.x), Math.min(root.from.y, to.y), Math.abs(to.x - root.from.x), Math.abs(to.y - root.from.y))
        }
        onReleased: mouse => {
            if (mouse.button !== Qt.LeftButton || !root.capture.open) return
            if (root.colour) root.takeColour()
            else if (root.box) root.capture.take(root.name, root.box, root.by)
            else root.takeAll()
            root.dragging = false
        }
    }

    // ---------------------------------------------------------------- the keys
    property bool moving: false
    Keys.onPressed: event => {
        const windows = root.windows.length
        event.accepted = true
        if (event.key === Qt.Key_Space) root.moving = true
        else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5) root.capture.mode = root.capture.modes[event.key - Qt.Key_1].id
        else if (event.key === Qt.Key_Tab) root.capture.next(1)
        else if (event.key === Qt.Key_Backtab) root.capture.next(-1)
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.colour) root.takeColour()
            else if (root.walked >= 0) root.capture.take(root.name, root.box, root.by)
            else root.takeAll()
        }
        else if (event.key === Qt.Key_Right && windows > 0) root.walked = (root.walked + 1) % windows
        else if (event.key === Qt.Key_Left && windows > 0) root.walked = (Math.max(0, root.walked) + windows - 1) % windows
        else if (event.key === Qt.Key_R && bar.last) root.capture.take(root.name, bar.last, root.by)
        else if (event.key === Qt.Key_W) root.capture.wait()
        else event.accepted = false
    }
    Keys.onReleased: event => { if (event.key === Qt.Key_Space && !event.isAutoRepeat) root.moving = false }

    // ---------------------------------------------------------------- the size, the glass, the bar
    // What it is and how large, inside its corner or above it
    Rectangle {
        visible: root.box !== null && root.box.w > 0
        readonly property bool above: root.box !== null && root.box.y > height + Theme.space2
        x: root.box ? Math.max(Theme.space1, Math.min(root.box.x, root.width - width - Theme.space1)) : 0
        y: root.box ? (above ? root.box.y - height - Theme.space1 : root.box.y + Theme.space2) : 0
        width: about.implicitWidth + 2 * Theme.space2
        height: Theme.space5
        radius: Theme.radiusSm
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
        Row {
            id: about
            anchors.centerIn: parent
            spacing: Theme.space2
            Label { textStyle: "caption"; color: Theme.text; text: root.box ? Math.round(root.box.w * root.by) + " × " + Math.round(root.box.h * root.by) : "" }
            Label {
                visible: !root.dragging && text !== ""
                width: Math.min(implicitWidth, 280)
                elide: Text.ElideRight
                textStyle: "caption"
                color: Theme.textMuted
                text: root.window ? root.window.title : ""
            }
        }
    }

    CaptureGlass {
        visible: pointer.containsMouse && !bar.over && still.status === Image.Ready && (root.colour || root.dragging)
        still: still
        at: Qt.point(pointer.mouseX, pointer.mouseY)
        by: root.by
        named: root.colour
    }

    CaptureBar {
        id: bar
        visible: root.here
        // Out of the way of a region that is being drawn
        opacity: root.dragging ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        enabled: !root.dragging
        capture: root.capture
        name: root.name
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.space6 }
        onAgain: if (last) root.capture.take(root.name, last, root.by)
    }
}
