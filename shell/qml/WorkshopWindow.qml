// What stands in the window Workshop: a dashboard. The run that is on takes most of it, beside it stands what waits and the
// sessions, under it the runs before and the usage. Every tile grows when it is pressed.
import QtQuick
import Strix

Stage {
    id: root

    FilesGlass { id: ground; anchors.fill: parent }

    // ------------------------------------------------------------ the head
    StrixMark { id: owl; x: Theme.space5; y: Theme.space4 + 5; width: 50; height: 38; ink: Theme.text; quiet: true; Accessible.ignored: true }
    Label { id: name; anchors { left: owl.right; leftMargin: Theme.space3; verticalCenter: owl.verticalCenter } text: "Workshop"; textStyle: "title-lg" }
    Label {
        anchors { left: name.right; leftMargin: Theme.space4; right: parent.right; rightMargin: board.side + Theme.space5 + Theme.space4; baseline: name.baseline }
        readonly property var s: WorkshopStore
        readonly property string now: !s.of ? "Nothing was tested yet" : s.gaming ? s.of.name + " waits for the game" : s.runs ? s.of.name + " is being tested" : s.bad ? s.of.name + " has a fault" : s.of.result === "green" ? s.of.name + " is green" : "The test of " + s.of.name + " was stopped"
        text: now + (s.open.length === 0 ? ", and nothing waits for you" : s.open.length === 1 ? ", and one thing waits for you" : ", and " + s.open.length + " things wait for you")
        color: Theme.textMuted
        elide: Text.ElideRight
    }

    // ------------------------------------------------------------ the tiles
    Item {
        id: board
        anchors { fill: parent; leftMargin: Theme.space5; rightMargin: Theme.space5; topMargin: Theme.space8 + Theme.space4; bottomMargin: Theme.space5 }
        readonly property int gap: Theme.space4
        /// The column of the chat, over the whole height
        readonly property int side: Math.max(380, Math.min(760, Math.round(width * 0.31)))
        readonly property int main: width - side - gap
        readonly property int low: Math.max(258, Math.min(420, Math.round(height * 0.55) - 136))
        readonly property int high: height - low - gap
        readonly property int third: Math.round((main - 2 * gap) * 0.355)
        readonly property rect full: Qt.rect(0, 0, width, height)

        component Tile: WorkshopTile { full: board.full; glass: ground }

        Tile {
            id: run
            name: "tests"
            title: "The run of the tests"
            place: Qt.rect(0, 0, board.main, board.high)
            WorkshopRun { anchors.fill: parent; tile: run }
        }
        Tile {
            id: asks
            name: "waiting"
            title: "Waits for you"
            place: Qt.rect(0, board.high + board.gap, board.third, board.low)
            WorkshopWaiting { anchors.fill: parent; tile: asks }
        }
        Tile {
            id: talks
            name: "sessions"
            title: "Sessions"
            place: Qt.rect(board.third + board.gap, board.high + board.gap, board.third, board.low)
            WorkshopSessions { anchors.fill: parent; tile: talks }
        }
        Tile {
            id: before
            name: "past"
            title: "The last 50 runs"
            place: Qt.rect(2 * (board.third + board.gap), board.high + board.gap, board.main - 2 * (board.third + board.gap), board.low)
            WorkshopPast { anchors.fill: parent; tile: before }
        }
        // In the head, beside the name of the window
        Tile {
            id: usage
            name: "usage"
            title: "Usage"
            place: Qt.rect(board.width - board.side, -74, board.side, 62)
            WorkshopUsage { anchors.fill: parent; tile: usage }
        }
        WorkshopChat {
            x: board.main + board.gap
            width: board.side
            height: board.height
            visible: opacity > 0
            opacity: WorkshopStore.page === "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        }
    }
    Shortcut { sequences: ["Escape", "Alt+Left"]; enabled: WorkshopStore.page !== ""; onActivated: WorkshopStore.back() }

    Toast { id: toast }
    Connections { target: WorkshopStore; function onFailed(text) { toast.show(text) } }
}
