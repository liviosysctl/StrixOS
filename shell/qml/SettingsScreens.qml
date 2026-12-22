// The screens as they stand beside each other, each with the picture it shows, on Settings ›
// Display. A press chooses one; pulled to another side of the others, it stands there from then on.
import QtQuick
import Strix

Item {
    id: root

    /// The screens and what was chosen for them (SettingsMonitors)
    required property var monitors
    property int at: 0
    signal chosen(int index)
    /// Pulled to a side of the others: auto-left, auto-right, auto-up or auto-down
    signal placed(int index, string side)

    readonly property var screens: root.monitors.screens
    readonly property int air: Theme.space5
    /// Where each screen stands, in the pixels of the desktop; the ones that are off stand in a
    /// row at the right
    readonly property var plan: {
        const lit = root.screens.filter(s => !s.off)
        let right = lit.reduce((most, s) => Math.max(most, s.x + s.wide), 0)
        return root.screens.map(s => {
            if (!s.off) return Qt.rect(s.x, s.y, s.wide, s.high)
            const r = Qt.rect(right + 240, 0, s.wide * 0.6, s.high * 0.6)
            right = r.x + r.width
            return r
        })
    }
    readonly property rect bounds: {
        if (root.plan.length === 0) return Qt.rect(0, 0, 1, 1)
        const x = Math.min(...root.plan.map(r => r.x))
        const y = Math.min(...root.plan.map(r => r.y))
        return Qt.rect(x, y, Math.max(...root.plan.map(r => r.x + r.width)) - x, Math.max(...root.plan.map(r => r.y + r.height)) - y)
    }
    readonly property real share: Math.min((width - 2 * air) / bounds.width, (height - 2 * air) / bounds.height, 0.16)

    /// The side of the other screens the middle of `rect` lies on
    function sideOf(index, rect) {
        const others = root.plan.filter((r, i) => i !== index && !root.screens[i].off)
        const x = Math.min(...others.map(r => r.x)), y = Math.min(...others.map(r => r.y))
        const w = Math.max(...others.map(r => r.x + r.width)) - x, h = Math.max(...others.map(r => r.y + r.height)) - y
        const dx = (rect.x + rect.width / 2 - x - w / 2) / (w + rect.width)
        const dy = (rect.y + rect.height / 2 - y - h / 2) / (h + rect.height)
        return Math.abs(dx) >= Math.abs(dy) ? (dx < 0 ? "auto-left" : "auto-right") : (dy < 0 ? "auto-up" : "auto-down")
    }

    implicitHeight: 208

    Repeater {
        model: root.screens
        SettingsPlate {
            id: one
            required property var modelData
            required property int index
            readonly property rect at: root.plan[index] || Qt.rect(0, 0, 1, 1)
            readonly property point home: Qt.point(
                Math.round((root.width - root.bounds.width * root.share) / 2 + (at.x - root.bounds.x) * root.share),
                Math.round((root.height - root.bounds.height * root.share) / 2 + (at.y - root.bounds.y) * root.share))
            readonly property bool movable: !modelData.off && root.monitors.lit.length > 1

            x: home.x
            y: home.y
            // A gap between two that touch
            width: Math.round(at.width * root.share) - Theme.space1
            height: Math.round(at.height * root.share) - Theme.space1
            z: pull.active ? 2 : chosen ? 1 : 0
            radius: Theme.radiusSm
            detail: 200
            source: Theme.wallpaper()
            name: root.monitors.called(modelData)
            chosen: index === root.at
            opacity: modelData.off ? 0.35 : 1
            onClicked: root.chosen(index)

            // The number the rows below speak of
            Rectangle {
                anchors.centerIn: parent
                width: label.width + 2 * Theme.space3
                height: Theme.control - Theme.space1
                radius: Theme.radiusSm
                color: Theme.alpha(Theme.background, 0.82)
                Label {
                    id: label
                    anchors.centerIn: parent
                    textStyle: "caption"
                    text: one.modelData.off ? one.modelData.name + ", off" : one.modelData.name
                }
            }
            DragHandler {
                id: pull
                enabled: one.movable
                onActiveChanged: {
                    if (active) return
                    const px = root.bounds.x + (one.x - (root.width - root.bounds.width * root.share) / 2) / root.share
                    const py = root.bounds.y + (one.y - (root.height - root.bounds.height * root.share) / 2) / root.share
                    root.placed(one.index, root.sideOf(one.index, Qt.rect(px, py, one.at.width, one.at.height)))
                    one.x = Qt.binding(() => one.home.x)
                    one.y = Qt.binding(() => one.home.y)
                }
            }
            Behavior on x { enabled: !pull.active; NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Behavior on y { enabled: !pull.active; NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
    }
}
