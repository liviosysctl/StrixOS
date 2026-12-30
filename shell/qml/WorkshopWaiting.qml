// What waits for a yes, a key or a word. Enlarged the chosen one stands beside the list as a card.
pragma ComponentBehavior: Bound
import QtQuick
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root
    property WorkshopTile tile
    readonly property var cards: WorkshopStore.cards
    readonly property var icons: ({ yes: "git-branch", key: "lock", question: "message-square", look: "image" })
    readonly property real more: Math.max(0, 2 * tile.grown - 1)

    WorkshopHead { id: head; text: "Waits for you"; note: WorkshopStore.open.length === 0 ? "Nothing" : String(WorkshopStore.open.length) }
    Flickable {
        id: list
        x: Theme.space4 - 4
        y: root.tile.mix(58, 70)
        width: root.tile.mix(root.tile.place.width - 2 * x, 400)
        height: parent.height - y - Theme.space3
        contentHeight: rows.height
        interactive: root.tile.open
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Glide { opacity: root.tile.grown; visible: root.cards.length > 0; target: entries.count === root.cards.length ? entries.itemAt(root.cards.findIndex(c => c.id === WorkshopStore.asked?.id)) : null }
        Column {
            id: rows
            width: list.width
            Repeater {
                id: entries
                model: root.cards
                WorkshopRow {
                    required property var modelData
                    width: rows.width
                    height: 62
                    iconName: root.icons[modelData.ask.kind]
                    title: modelData.ask.title
                    note: (modelData.ask.from ? modelData.ask.from + ", " : "") + Words.when(modelData.at, WorkshopStore.now)
                    word: modelData.answer ? "Answered" : ""
                    // On the dashboard no row is shown by half
                    opacity: !root.tile.open && y + height > list.height ? 0 : word === "" ? 1 : 0.55
                    chosen: root.tile.open && WorkshopStore.asked?.id === modelData.id
                    onClicked: WorkshopStore.ask(modelData.id)
                }
            }
        }
    }

    Rectangle { x: 400 + 2 * Theme.space4; y: 66; width: Theme.lineHair; height: parent.height - y - Theme.space4; color: Theme.rowLine; opacity: root.more }
    Flickable {
        x: 400 + 2 * Theme.space4 + Theme.space6
        y: 66
        width: Math.min(860, root.tile.full.width - x - Theme.space6)
        height: root.height - y - Theme.space3
        visible: opacity > 0
        opacity: root.more
        contentHeight: card.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        WorkshopCard {
            id: card
            width: parent.width
            card: WorkshopStore.asked
            visible: !!card
        }
    }
    EmptyState { visible: root.more > 0 && root.cards.length > 0 && !WorkshopStore.asked; opacity: root.more; anchors.centerIn: parent; title: "Nobody waits for this card any more"; text: "The one who asked has ended. The others stand at the left." }
    EmptyState { visible: root.more > 0 && root.cards.length === 0; opacity: root.more; anchors.centerIn: parent; title: "Nothing waits for you"; text: "A yes, a key or a question comes here, and a message on the desktop with it." }
}
