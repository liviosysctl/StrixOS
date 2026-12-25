// The to-dos as a slide of their own (ApContent): the corridor to the way out, large, with a
// numbered box for each of them (ApProp3D), what is next and the door named on it, and beside
// it the list: every open to-do with when it is due, ticked off at its number, and the line to
// add one.
import QtQuick

ApTodosBase {
    id: slide

    readonly property int open: ap.todos.length
    readonly property var next: ranked.length > 0 ? ranked[0] : null
    /// The list takes the left third, the corridor the rest
    readonly property real listWide: Math.min(ApStyle.px(620), width * 0.36)
    /// As far apart as there is room for, and smaller where they stand close
    readonly property real room: height - scroll.y - write.height - ApStyle.px(6)
    readonly property real pitch: Math.max(ApStyle.px(29), Math.min(ApStyle.px(41), room / Math.max(1, open + 1)))
    readonly property bool many: pitch < ApStyle.px(37)
    readonly property real size: many ? 18 : 21
    readonly property real lineHigh: ApStyle.px(size * 1.25)

    implicitHeight: fits

    ApHead {
        id: head
        note: slide
        width: slide.listWide
        leadSize: 38
        size: 23
        lead: !slide.signedIn ? "Signed out." : slide.open === 0 ? "Nothing" : slide.open + (slide.open === 1 ? " to-do" : " to-dos")
        said: !slide.signedIn ? "Super A is the place for that."
            : (slide.open <= 1 ? "stands" : "stand") + " between you and the way out." + slide.dueWords
    }
    ApScroll {
        id: scroll
        y: head.height + ApStyle.px(22)
        width: slide.listWide
        height: Math.min(list.height, slide.room)
        contentHeight: list.height
        Column {
            id: list
            width: parent.width
            Repeater {
                model: slide.ranked
                Item {
                    id: step
                    required property var modelData
                    required property int index
                    readonly property var due: slide.dueOf(modelData)
                    width: list.width
                    height: Math.max(slide.pitch, what.lineCount * slide.lineHigh + ApStyle.px(slide.many ? 8 : 14))
                    ApRing {
                        y: Math.round((slide.pitch - height) / 2)
                        size: slide.many ? 22 : 27
                        number: step.index + 1
                        filled: step.due.late
                        ticks: true
                        onTicked: slide.ap.tick(step.modelData)
                    }
                    ApText {
                        id: what
                        x: ApStyle.px(slide.many ? 34 : 42)
                        y: Math.round((slide.pitch - slide.lineHigh) / 2)
                        width: parent.width - x
                        size: slide.size
                        textFormat: Text.StyledText
                        lineHeightMode: Text.FixedHeight
                        lineHeight: slide.lineHigh
                        wrapMode: Text.WordWrap
                        maximumLineCount: 4
                        text: slide.told(step.modelData, step.modelData.title, true)
                    }
                }
            }
        }
    }
    ApWrite {
        id: write
        visible: slide.signedIn
        y: scroll.y + scroll.height + (slide.open > 0 ? ApStyle.px(6) : 0)
        width: slide.listWide
        size: 21
        hint: "A new to-do"
        onAccepted: text => slide.ap.addTodo(text)
    }

    // The corridor, with what is next and the door named over it
    ApPropSlot {
        id: corridor
        kind: "door"
        x: slide.listWide + ApStyle.px(80)
        width: slide.width - x
        height: width * seen.tall
        y: Math.max(notes.height + ApStyle.px(24), (slide.height - height) * 0.62)
    }
    Binding { target: corridor.item; property: "open"; value: slide.open; when: corridor.ready }
    Binding { target: corridor.item; property: "manned"; value: slide.signedIn; when: corridor.ready }
    Binding { target: corridor.item; property: "live"; value: slide.ap.open; when: corridor.ready }
    ApPropView { id: seen; kind: "door"; width: corridor.width; height: corridor.height }
    Item {
        id: notes
        readonly property point door: Qt.point(corridor.x + seen.door.x, corridor.y + seen.door.y)
        readonly property point first: Qt.point(corridor.x + seen.box(0, slide.open).x, corridor.y + seen.box(0, slide.open).y)
        opacity: corridor.stands ? 1 : 0
        height: Math.max(next.height, exit.height)
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240) } }
        ApNote {
            id: next
            visible: slide.next !== null
            x: corridor.x + ApStyle.px(20)
            width: Math.min(ApStyle.px(440), notes.door.x - ApStyle.px(230) - x)
            leadSize: 26
            size: 20
            lead: "Next:"
            said: slide.next ? slide.next.title : ""
        }
        ApWire {
            visible: next.visible
            from: Qt.point(Math.min(notes.first.x, next.x + ApStyle.px(3)), next.y + next.height + ApStyle.px(6))
            to: notes.first
            elbowAt: corridor.y - ApStyle.px(16)
        }
        ApNote {
            id: exit
            x: Math.min(slide.width - width, notes.door.x - ApStyle.px(150))
            width: ApStyle.px(300)
            leadSize: 26
            size: 20
            lead: "The way out"
            said: !slide.signedIn ? "is kept for those who signed in." : slide.open === 0 ? "stands open. You may go now." : slide.open > 8
                ? "has " + slide.lower(slide.words(slide.open - 8)) + " more waiting behind it." : "opens when nothing is left to do."
        }
        ApWire { from: Qt.point(notes.door.x, exit.y + exit.height + ApStyle.px(6)); to: notes.door }
    }
}
