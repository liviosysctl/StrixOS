// The assistant in a quick panel, under his head in the bar: he himself as he lives, large enough for everything he
// brings, what he is doing in one line, and what waits, each with the way there. A press on him shows it once more.
import QtQuick
import Strix

QuickPanel {
    id: root

    implicitWidth: 340
    reading: Butler.name
    caption: Butler.words
    aside: IconButton {
        id: more
        iconName: "settings"
        Accessible.name: "Settings of " + Butler.name
        onClicked: root.settings("assistant")
        Hint { of: more; text: "Settings" }
    }

    Item {
        width: parent.width
        height: 200
        ButlerFace { anchors.fill: parent; moves: root.visible }
    }
    ListRow {
        visible: Butler.critical.length > 0
        width: parent.width
        iconName: "triangle-alert"
        text: Butler.critical.length > 0 ? Butler.critical[Butler.critical.length - 1].summary : ""
        detail: Butler.critical.length > 1 ? "and " + (Butler.critical.length - 1) + " more" : ""
        onClicked: Popups.show("notifications", Popups.screen)
    }
    ListRow {
        visible: Butler.waits > 0
        width: parent.width
        iconName: "list-checks"
        text: Butler.waits === 1 ? "A question for you" : Butler.waits + " questions for you"
        detail: "Yes or no"
        onClicked: root.go()
    }
    ListRow {
        visible: Butler.fresh > 0
        width: parent.width
        iconName: "file-text"
        text: Butler.fresh === 1 ? "An answer is ready" : Butler.fresh + " answers are ready"
        onClicked: root.go()
    }
    ListRow {
        visible: Butler.counts
        width: parent.width
        iconName: "clock"
        text: DeskBoard.timerTitle
        detail: DeskBoard.clock(DeskBoard.timerLeft)
    }
    ListRow {
        visible: Butler.chat
        width: parent.width
        iconName: "message-square"
        text: "Open the chat"
        detail: "Super A"
        onClicked: root.go()
    }

    function go() { Popups.close(); Butler.open() }
}
