// A calendar to work in: the month with the day that is picked, the field for a new event on it, the
// seven days from there, and under them the event that was clicked, with the way to delete it. The
// month takes the keys too: the arrows go to the day beside or a week on, Page Up and Page Down a
// month, Home back to today.
//   PlannerCalendar { id: calendar; app: root; width: 480; height: parent.height }
//   StepBack { field: calendar.field.field }             (Escape empties the field first)
//   StepBack { when: root.picked !== null; onTaken: root.picked = null }
// It knows nothing of where the events come from. `app` is any object with
//   day: date, picked: var    which it sets: the day, and the event clicked (of `days`) or null
//   now: date                 the present, for today and the line of the hour
//   days: list                the seven days from `day` as Agenda takes them; an event also has `key`
//                             and `span`, when it is in words
//   addDays(date, n), addEvent(text), removeEvent(event)
// `giveBack(text)` puts a text back into the field when it could not be saved.
import QtQuick
import Quickshell
import Strix

Surface {
    id: root

    /// Who has the events: see above
    required property var app
    readonly property alias field: entry
    /// What was typed comes back when it could not be saved
    function giveBack(text) { if (entry.text === "") entry.text = text }

    elevation: "none"
    inset: Theme.space4

    function pick(day) {
        root.app.day = day
        if (day.getMonth() !== month.month.getMonth() || day.getFullYear() !== month.month.getFullYear()) month.month = day
    }
    function sameDay(a, b) { return a.toDateString() === b.toDateString() }

    Column {
        id: head
        x: Theme.space4
        y: Theme.space4
        width: parent.width - 2 * Theme.space4
        spacing: Theme.space3

        Item {
            width: parent.width
            height: Math.max(title.height, today.height)
            Label { id: title; anchors.verticalCenter: parent.verticalCenter; textStyle: "title"; color: Theme.accentText; text: "Calendar" }
            Button {
                id: today
                visible: !root.sameDay(root.app.day, root.app.now) || month.month.getMonth() !== root.app.now.getMonth() || month.month.getFullYear() !== root.app.now.getFullYear()
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                variant: "quiet"
                text: "Today"
                onClicked: root.pick(new Date())
            }
        }

        Item {
            width: parent.width
            height: month.height
            Calendar {
                id: month
                width: parent.width
                today: root.app.now
                onPicked: day => root.pick(day)
            }
            // The day that is picked, drawn over the month of StrixUI, which marks only today. It has
            // the focus of the month as well
            Item {
                id: mark
                anchors.fill: parent
                activeFocusOnTab: true
                readonly property int at: month.days.findIndex(d => root.sameDay(d, root.app.day))
                Rectangle {
                    visible: mark.at >= 0
                    x: (mark.at % 7) * Theme.control
                    y: month.height - 6 * Theme.control + Math.floor(mark.at / 7) * Theme.control
                    width: Theme.control
                    height: Theme.control
                    radius: Theme.radiusMd
                    color: "transparent"
                    border { width: mark.activeFocus ? Theme.lineBold : Theme.lineHair; color: mark.activeFocus ? Theme.focus : Theme.borderStrong }
                }
                Keys.onPressed: event => {
                    const day = root.app.day
                    const by = ({ [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -7, [Qt.Key_Down]: 7 })[event.key]
                    if (by) root.pick(root.app.addDays(day, by))
                    else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                        // The same day of the month, or its last one where it is shorter
                        const to = new Date(day.getFullYear(), day.getMonth() + (event.key === Qt.Key_PageDown ? 1 : -1), 1)
                        const last = new Date(to.getFullYear(), to.getMonth() + 1, 0).getDate()
                        root.pick(new Date(to.getFullYear(), to.getMonth(), Math.min(day.getDate(), last)))
                    }
                    else if (event.key === Qt.Key_Home) root.pick(new Date())
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) entry.field.forceActiveFocus()
                    else return
                    event.accepted = true
                }
            }
        }

        TextField {
            id: entry
            width: parent.width
            placeholderText: "On " + Qt.formatDate(root.app.day, "ddd d MMM") + ": \"10:00 Dentist\" or \"Holiday\""
            onAccepted: { root.app.addEvent(text); text = "" }
        }
    }

    Flickable {
        id: scroll
        anchors { top: head.bottom; bottom: detail.top; left: parent.left; right: parent.right; margins: Theme.space4 }
        contentHeight: agenda.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Agenda {
            id: agenda
            width: parent.width
            days: root.app.days
            now: root.sameDay(root.app.day, root.app.now) ? Qt.formatTime(root.app.now, "hh:mm") : ""
            onActivated: event => root.app.picked = root.app.picked && root.app.picked.key === event.key ? null : event
        }
    }
    // Another day starts at its top
    Connections {
        target: root.app
        function onDayChanged() { scroll.contentY = 0 }
    }

    // The event that was clicked
    Surface {
        id: detail
        visible: root.app.picked !== null
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space4 }
        height: visible ? Math.max(words.implicitHeight, drop.height) + 2 * Theme.space3 : 0
        inset: Theme.space3
        Column {
            id: words
            anchors { left: parent.left; right: tools.left; leftMargin: Theme.space3; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
            Label { width: parent.width; textStyle: "label"; elide: Text.ElideRight; text: root.app.picked ? root.app.picked.title : "" }
            Label {
                width: parent.width
                elide: Text.ElideRight
                textStyle: "caption"
                color: Theme.textMuted
                text: root.app.picked ? [root.app.picked.span, root.app.picked.note, root.app.picked.key].filter(s => s).join(" · ") : ""
            }
        }
        Row {
            id: tools
            anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
            IconButton { id: drop; iconName: "trash-2"; onClicked: root.app.removeEvent(root.app.picked); Hint { of: drop; text: "Delete" } }
            IconButton { id: shut; iconName: "x"; onClicked: root.app.picked = null; Hint { of: shut; text: "Close" } }
        }
    }
}
