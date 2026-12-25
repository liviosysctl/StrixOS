// A job on a schedule: what is done and when. The hour and the day are typed, as in the calendar.
import QtQuick
import Strix
import "ChatLists.js" as Lists

Column {
    id: root

    /// { text, when } of the one that is changed, or {}
    required property var job
    signal kept(var job)
    signal shut()
    readonly property var kinds: [["daily", "Every day"], ["weekdays", "Weekdays"], ["mon", "Every Monday"], ["tue", "Every Tuesday"], ["wed", "Every Wednesday"], ["thu", "Every Thursday"], ["fri", "Every Friday"], ["sat", "Every Saturday"], ["sun", "Every Sunday"], ["monthly", "Every month"], ["once", "Once"]]
    property string every: "daily"
    readonly property string when: Lists.scheduled({ every: root.every, at: hour.text, on: root.every === "once" ? Lists.dated(day.text) : day.text })
    readonly property bool good: words.text.trim() !== "" && root.when !== ""
    topPadding: Theme.space3
    bottomPadding: Theme.space3
    spacing: Theme.space3

    Component.onCompleted: {
        const s = Lists.schedule(root.job.when) || { every: "daily", at: "08:00", on: "" }
        words.text = root.job.text || ""
        root.every = s.every
        hour.text = s.at
        day.text = s.on
        words.forceActiveFocus()
        words.cursorPosition = words.length
    }
    Keys.onEscapePressed: root.shut()
    function keep() { if (root.good) root.kept({ text: words.text.trim(), when: root.when }) }

    Rectangle {
        width: parent.width
        height: Math.max(62, words.implicitHeight + 2 * Theme.space2)
        radius: Theme.radiusMd
        color: Theme.alpha(Theme.surfaceSunken, 0.5)
        border { width: Theme.lineHair; color: words.activeFocus ? Theme.focus : Theme.alpha(Theme.text, 0.28) }
        ChatWords { id: words; x: Theme.space2; y: Theme.space2; width: parent.width - 2 * x; height: parent.height - 2 * y; font.pixelSize: 13; hint: "What should be done"; onSent: root.keep(); Keys.onTabPressed: kind.forceActiveFocus(Qt.TabFocusReason) }
    }
    Row {
        spacing: Theme.space2
        Button { id: kind; iconName: "calendar"; text: (root.kinds.find(k => k[0] === root.every) || ["", ""])[1]; Accessible.name: "How often: " + text; onClicked: kinds.popup(kind, 0, kind.height + Theme.space1) }
        TextField { id: day; visible: root.every === "monthly" || root.every === "once"; width: root.every === "once" ? 110 : 48; placeholderText: root.every === "once" ? "24.12." : "1"; field.Accessible.name: root.every === "once" ? "Which day" : "Which day of the month"; onAccepted: root.keep() }
        TextField { id: hour; width: 68; placeholderText: "08:00"; field.Accessible.name: "At what hour"; onAccepted: root.keep() }
    }
    ChatPop {
        id: kinds
        Instantiator {
            model: root.kinds
            delegate: MenuItem { required property var modelData; iconName: root.every === modelData[0] ? "check" : ""; leftPadding: iconName === "" ? 2 * Theme.space2 + Theme.icon : Theme.space2; text: modelData[1]; onTriggered: root.every = modelData[0] }
            onObjectAdded: (index, object) => kinds.insertItem(index, object)
            onObjectRemoved: (index, object) => kinds.removeItem(object)
        }
    }
    Row {
        spacing: Theme.space1
        Button { text: root.job.id === undefined ? "Add it" : "Keep it"; enabled: root.good; onClicked: root.keep() }
        Button { variant: "quiet"; text: "Leave it"; onClicked: root.shut() }
    }
}
