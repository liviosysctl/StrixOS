// A month as a grid that fills the room it is given: Monday first, today on the accent, the days of
// the months beside it left out, a mark under a day with an event. With `leaf` on it can be turned.
import QtQuick
import Strix
import "../read/words.js" as Words

Item {
    id: root

    /// Any day of the month shown, and today
    property date month: new Date()
    property date today: new Date()
    property bool weeks: false
    /// Days that carry a mark: { "2026-11-24": 2 }, the month counted from 0
    property var marks: ({})
    property bool presses: false
    signal picked(date day)

    readonly property date first: new Date(month.getFullYear(), month.getMonth(), 1)
    readonly property int before: (first.getDay() + 6) % 7
    readonly property int days: new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
    readonly property int lines: Math.ceil((before + days) / 7)
    readonly property real side: weeks ? 28 : 0
    readonly property real cellW: (width - side) / 7
    readonly property real head: 18
    readonly property real cellH: Math.min(cellW * 1.4, (height - head) / Math.max(5, lines))
    readonly property real pill: Math.min(28, cellW - 1, cellH - 1)

    function key(day) { return month.getFullYear() + "-" + month.getMonth() + "-" + day }

    Repeater {
        model: 7
        Label {
            required property int index
            x: root.side + index * root.cellW
            width: root.cellW
            horizontalAlignment: Text.AlignHCenter
            text: root.cellW < 24 ? "MTWTFSS"[index] : ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][index]
            textStyle: "micro"
            color: Theme.textMuted
        }
    }
    Repeater {
        model: root.weeks ? root.lines : 0
        Label {
            required property int index
            y: root.head + index * root.cellH
            height: root.cellH
            text: String(Words.week(new Date(root.first.getFullYear(), root.first.getMonth(), 1 - root.before + index * 7)))
            textStyle: "micro"
            color: Theme.textMuted
        }
    }
    Repeater {
        model: root.days
        Item {
            id: day
            required property int index
            readonly property int at: root.before + index
            readonly property bool now: root.today.getDate() === index + 1 && root.today.getMonth() === root.month.getMonth() && root.today.getFullYear() === root.month.getFullYear()
            readonly property int events: root.marks[root.key(index + 1)] || 0
            x: root.side + (at % 7) * root.cellW
            y: root.head + Math.floor(at / 7) * root.cellH
            width: root.cellW
            height: root.cellH
            Accessible.role: root.presses ? Accessible.Button : Accessible.StaticText
            Accessible.name: (index + 1) + " " + Words.MONTHS[root.month.getMonth()] + (events ? ", " + events + (events === 1 ? " event" : " events") : "")

            Rectangle {
                anchors.centerIn: parent
                width: root.pill
                height: root.pill
                radius: Theme.radiusSm
                color: day.now ? Theme.accent : Theme.alpha(Theme.text, over.hovered ? 0.1 : 0)
                Behavior on color { ColorAnimation { duration: Theme.durFast } }
            }
            Label {
                anchors.centerIn: parent
                text: String(day.index + 1)
                textStyle: root.pill < 22 ? "micro" : "caption"
                color: day.now ? Theme.inkOnAccent : Theme.text
                font.weight: day.now ? 600 : 400
            }
            Rectangle {
                visible: day.events > 0 && root.pill >= 17 && !(day.now && root.pill < 22)
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.verticalCenter; bottomMargin: -root.pill / 2 + (root.pill < 22 ? 0 : 3) }
                width: day.events > 1 ? 8 : 3
                height: root.pill < 22 ? 2 : 3
                radius: 1.5
                color: day.now ? Theme.inkOnAccent : Theme.textMuted
            }
            HoverHandler { id: over; enabled: root.presses; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: root.presses; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.picked(new Date(root.month.getFullYear(), root.month.getMonth(), day.index + 1)) }
        }
    }
}
