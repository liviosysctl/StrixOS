// This system: its version, whether a newer one is ready, and how long it has been running.
import QtQuick
import Quickshell
import Strix
import qs
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    opens: "Open the versions of this system"
    onOpened: Quickshell.execDetached(["strix-settings", "versions"])

    Use { of: Machine; when: widget.live }
    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Hours }

    readonly property string state: Machine.update ? (Machine.changes.length > 1 ? Machine.changes.length + " changes are ready" : "An update is ready") : Machine.restart ? "Restart for the new kernel" : "Up to date"
    readonly property string sign: Machine.update ? "download" : Machine.restart ? "rotate-cw" : "circle-check"
    readonly property var facts: {
        const out = [["Running", Machine.uptime > 0 ? Words.span(Machine.uptime) : ""], ["Kernel", Machine.kernel.replace(/-.*$/, "")]]
        if (Machine.generation) out.push(["Generation", String(Machine.generation)])
        if (Machine.backup) out.push(["Backup", !Machine.backup.ok ? "Failed" : Machine.backup.at ? Words.ago(Machine.backup.at, clock.date) : "Not yet"])
        else if (Machine.built) { const p = Machine.built.split("-").map(Number); out.push(["Packages", Words.ago(new Date(p[0], p[1] - 1, p[2]), clock.date)]) }
        return out
    }
    function word(change) { return typeof change === "string" ? change : change.subject || change.title || change.message || "" }

    readonly property real half: (width - 2 * padding - Theme.space5) / 2
    Reading { id: head; width: widget.cols > 3 ? widget.half : parent.width; caption: Machine.name; value: Machine.version || "–" }
    readonly property var ran: Words.span(Machine.uptime).split(" ")
    Reading { visible: widget.large && widget.cols > 3; x: widget.half + Theme.space5; width: widget.half; caption: "Running for"; value: widget.ran[0]; unit: widget.ran.slice(1).join(" ") }

    component State: Item {
        id: state
        height: update.visible ? Theme.control : 16
        Icon { visible: !update.visible; name: widget.sign; size: 14; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Label { visible: !update.visible; x: 14 + Theme.space1 + 2; width: parent.width - x; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: widget.state; textStyle: "caption"; color: Machine.restart ? Theme.text : Theme.textMuted }
        Button { id: update; visible: Machine.update; variant: "primary"; iconName: "download"; text: "Update"; loading: Updater.starting; onClicked: Updater.start() }
        Label { visible: update.visible && state.width > 200; anchors { left: update.right; leftMargin: Theme.space3; verticalCenter: parent.verticalCenter } text: widget.state; textStyle: "caption"; color: Theme.textMuted }
    }
    State { visible: !widget.tall && !widget.large; anchors.bottom: parent.bottom; width: widget.small ? parent.width : head.width }
    State { id: under; visible: widget.tall || widget.large; y: head.height + Theme.space3; width: parent.width }

    // Large: what the update brings
    Column {
        id: news
        visible: widget.large && Machine.update && Machine.changes.length > 0
        anchors { top: under.bottom; topMargin: Theme.space4; bottom: facts.top; bottomMargin: Theme.space4 }
        width: parent.width
        clip: true
        Label { text: "What is new"; textStyle: "caption"; color: Theme.textMuted; bottomPadding: Theme.space1 }
        Repeater {
            model: news.visible ? Machine.changes.slice(0, Math.max(0, Math.floor((news.height - 20) / 24))) : []
            Entry { required property var modelData; width: news.width; text: widget.word(modelData) }
        }
    }
    Column {
        id: facts
        visible: !widget.small && widget.cols !== 3 || widget.large
        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: -4 }
        width: widget.wide ? widget.half : parent.width
        spacing: widget.wide ? 13 : news.visible ? Theme.space1 : ruled
        readonly property real ruled: Math.min(24, Math.max(Theme.space1, (widget.height - 32 - 64 - Theme.space3 - 30 - Theme.space4 - 24 * shown.length) / Math.max(1, shown.length)))
        readonly property var shown: widget.large && widget.cols > 3 ? widget.facts.slice(1) : widget.facts
        Repeater {
            model: facts.shown
            Entry {
                id: fact
                required property var modelData
                required property int index
                width: facts.width
                text: modelData[0]
                value: modelData[1]
                Rectangle { visible: !widget.wide && !news.visible; y: -facts.spacing / 2; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.14) }
            }
        }
    }
}
