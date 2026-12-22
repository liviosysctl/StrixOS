// The to-dos on Aperture's slide (ApContent): how many stand between him and the way out, and under
// the rule the to-dos, one to a line, each with its number in a ring as on its box in the
// corridor, and at the end of the line when it is due, in a column of its own. What is late stands
// first, its ring filled and its hour bold. Where not all have room a line says how many more
// wait, with a leader to the door at the end of the corridor (ApProp3D). A title too long for its
// line is cut: the whole of it stands on the slide of its own.
import QtQuick

ApTodosBase {
    id: todo

    readonly property int open: ap.todos.length
    readonly property real pitch: ApStyle.px(32)
    /// What the list has, and how many lines that is; the corridor keeps what it needs as long as
    /// that leaves three to-dos
    readonly property real room: height - head.foot
    readonly property int beside: Math.floor((room - ApStyle.px(132)) / pitch)
    readonly property bool roomy: open === 0 || beside >= Math.min(3, open)
    readonly property int lines: Math.max(1, roomy ? beside : Math.floor(room / pitch))
    readonly property int shown: open <= lines ? open : Math.max(1, lines - 1)
    readonly property int more: open - shown

    ApHead {
        id: head
        note: todo
        lead: !todo.signedIn ? "Signed out." : todo.open === 0 ? "Nothing" : todo.open + (todo.open === 1 ? " to-do" : " to-dos")
        said: !todo.signedIn ? "Super A opens the sidebar for that." : "between you and the way out."
    }
    Column {
        id: list
        y: head.foot
        width: parent.width
        Repeater {
            model: todo.ranked.slice(0, todo.shown)
            Item {
                id: step
                required property var modelData
                required property int index
                readonly property var due: todo.dueOf(modelData)
                width: list.width
                height: todo.pitch
                ApRing {
                    id: ring
                    anchors.verticalCenter: parent.verticalCenter
                    size: 22
                    number: step.index + 1
                    filled: step.due.late
                    ticks: true
                    onTicked: todo.ap.tick(step.modelData)
                }
                ApText {
                    anchors { left: ring.right; leftMargin: ApStyle.px(10); right: when.left; rightMargin: ApStyle.px(12); baseline: when.baseline }
                    text: ApStyle.whole(step.modelData.title)
                }
                ApText {
                    id: when
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    font.weight: step.due.late ? Font.Bold : Font.Normal
                    color: step.due.late ? ApStyle.ink : ApStyle.inkSoft
                    elide: Text.ElideNone
                    text: step.due.brief
                }
            }
        }
        ApText {
            id: rest
            visible: todo.more > 0
            x: ApStyle.px(32)
            width: parent.width - x
            height: todo.pitch
            verticalAlignment: Text.AlignVCenter
            color: ApStyle.inkSoft
            text: (todo.more === 1 ? "One more waits" : todo.words(todo.more) + " more wait") + " behind the door."
        }
    }
    // What is left of the note: the corridor with a box for every to-do, the door at its end,
    // and someone on the way there; it stands at the foot of the note
    ApPropSlot {
        id: corridor
        readonly property real room: todo.height - list.y - list.height - ApStyle.px(10)
        kind: "door"
        fits: todo.roomy && room >= ApStyle.px(90)
        height: fits ? Math.min(room, todo.width * 168 / 446) : 0
        width: Math.min(todo.width, height * 446 / 168)
        // With nothing on the way it is what the note has to say, and follows at once
        y: todo.open === 0 ? list.y : todo.height - height
    }
    Binding { target: corridor.item; property: "open"; value: todo.open; when: corridor.ready }
    Binding { target: corridor.item; property: "manned"; value: todo.signedIn; when: corridor.ready }
    Binding { target: corridor.item; property: "live"; value: todo.ap.open; when: corridor.ready }
    ApPropView { id: seen; kind: "door"; width: corridor.width; height: corridor.height }
    // The leader from the end of the line to the door
    ApWire {
        readonly property point door: Qt.point(corridor.x + seen.door.x, corridor.y + seen.door.y)
        visible: rest.visible && corridor.stands
        across: true
        from: Qt.point(Math.min(rest.x + rest.contentWidth + ApStyle.px(9), door.x), list.y + rest.y + rest.height / 2 + ApStyle.px(1))
        to: door
    }
}
