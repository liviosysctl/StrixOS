// This machine on Aperture's slide (ApContent): how full each of its parts is, as figures one can
// read from across the room, on the edge of the column; from each a leader to the part in the
// machine lifted apart beside them (ApProp3D).
import QtQuick

ApMachineBase {
    id: stack

    ApHead { id: head; note: stack; lead: "This machine"; said: stack.health }
    ApPropSlot {
        id: picture
        kind: "machine"
        turn: 2
        y: head.foot
        height: Math.max(ApStyle.px(60), stack.height - y)
        width: Math.min(stack.width * 0.56, height * 215 / 312)
        x: stack.width - width
    }
    Binding { target: picture.item; property: "shares"; value: stack.parts.map(p => p.value); when: picture.ready }
    Binding { target: picture.item; property: "live"; value: stack.ap.open; when: picture.ready }
    ApPropView { id: seen; kind: "machine"; width: picture.width; height: picture.height }

    /// The parts stand so far from each other that the figure has its name under it; else beside it
    readonly property bool roomy: seen.corner(1, -1).y - seen.corner(0, -1).y >= ApStyle.px(58)
    Repeater {
        model: 3
        Item {
            id: part
            required property int index
            readonly property var what: stack.parts[index]
            readonly property point to: Qt.point(picture.x + seen.corner(index, -1).x, picture.y + seen.corner(index, -1).y)
            ApText {
                id: share
                y: part.to.y - baselineOffset + ApStyle.px(stack.roomy ? 8 : 7)
                kind: "lead"
                size: stack.roomy ? 30 : 20
                elide: Text.ElideNone
                text: stack.percent(part.what.value)
            }
            ApText {
                id: name
                x: stack.roomy ? 0 : ApStyle.px(58)
                anchors.baseline: share.baseline
                anchors.baselineOffset: stack.roomy ? ApStyle.px(23) : 0
                color: ApStyle.inkSoft
                elide: Text.ElideNone
                text: part.what.name + (part.index === 1 && stack.roomy ? ", " + stack.gib(stack.ap.memUsed) + " GiB" : "")
            }
            ApWire { from: Qt.point((stack.roomy ? share.width : name.x + name.width) + ApStyle.px(12), part.to.y); to: part.to; across: true }
        }
    }
}
