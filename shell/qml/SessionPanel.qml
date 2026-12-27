// The power symbol's quick panel: lock, sleep, log out, restart and shut down, the same actions
// as the System group of Search (shell/menu.toml). What ends the session or the machine asks once
// more in its own row, for a few seconds: the second click or Enter does it, Escape goes back.
// Found in Search or started by a key they ask here as well (Popups.ask, bar ask in the menu).
import QtQuick
import Quickshell
import Strix

QuickPanel {
    id: root

    /// One of the rows ran: the panel closes
    signal done()

    function run(command) {
        root.done()
        Quickshell.execDetached(command)
    }

    /// The row that asks: "", "log-out", "restart" or "shut-down", and the row itself
    property string asking: ""
    readonly property Item answer: rows.find(r => r.asks) || null
    readonly property var rows: [out, again, off]
    function ask(what) {
        root.asking = what
        patience.restart()
    }
    Timer { id: patience; interval: 6000; onTriggered: root.asking = "" }
    onVisibleChanged: {
        root.asking = ""
        if (root.visible && Popups.question !== "") root.ask(Popups.question)
        Popups.question = ""
    }
    Connections {
        target: Popups
        function onQuestionChanged() {
            if (!root.visible || Popups.question === "") return
            root.ask(Popups.question)
            Popups.question = ""
        }
    }
    StepBack { when: root.visible && root.asking !== ""; onTaken: root.asking = "" }

    component Ending: ListRow {
        id: ending
        property string what
        property string title
        property string question
        property var command
        readonly property bool asks: root.asking === ending.what
        width: parent.width
        text: ending.asks ? ending.question : ending.title
        onClicked: ending.asks ? root.run(ending.command) : root.ask(ending.what)
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusMd
            color: Theme.error
            opacity: ending.asks ? 0.3 : ending.what === "shut-down" && ending.hovered ? 0.14 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        }
    }

    reading: Quickshell.env("USER") || "Session"
    implicitWidth: 240
    // The owl beside the name does what the row under the pointer or the keys would do
    aside: StrixMark {
        width: 76
        height: 76
        ink: Theme.text
        quiet: true
        sign: at(lock) ? "locked" : at(sleep) ? "" : "power"
        open: at(sleep) ? 0 : 1
        bad: root.answer !== null
        function at(row) { return row.hovered || row.visualFocus }
        Behavior on open { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.InOutQuad } }
    }

    ListRow { id: lock; width: parent.width; iconName: "lock"; text: "Lock"; detail: "Super Esc"; onClicked: root.run(["loginctl", "lock-session"]) }
    ListRow { id: sleep; width: parent.width; iconName: "moon"; text: "Suspend"; onClicked: root.run(["systemctl", "suspend"]) }
    Ending { id: out; what: "log-out"; iconName: "log-out"; title: "Log out"; question: "Log out now?"; command: ["hyprctl", "dispatch", "hl.dsp.exit()"] }
    Ending { id: again; what: "restart"; iconName: "rotate-cw"; title: "Restart"; question: "Restart now?"; command: ["systemctl", "reboot"] }
    Ending { id: off; what: "shut-down"; iconName: "power"; title: "Shut down"; question: "Shut down now?"; command: ["systemctl", "poweroff"] }
}
