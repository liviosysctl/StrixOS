// The assistant on the desktop: here he lives, with everything he does and brings (packages/butler). A press on him shows
// what he has. Larger, a line under him says what he is doing, and leads to the chat.
// He moves only while the desktop itself is in view: under windows, and while his panel is open, he stands as he would.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Strix
import qs
import qs.widgets.parts

DeskWidget {
    id: widget

    /// The line under him
    property bool line: true

    padding: 0
    readonly property bool written: line && !small && height >= 200
    /// No window stands on the desktop of this screen
    readonly property bool bare: {
        const screen = widget.QsWindow.window ? widget.QsWindow.window.screen : null
        const monitor = screen ? Hyprland.monitorFor(screen) : null
        const workspace = monitor ? monitor.activeWorkspace : null
        return !workspace || workspace.toplevels.values.length === 0
    }

    Nothing {
        visible: !Butler.on
        anchors.margins: Theme.space4
        iconName: "top-hat"
        title: Butler.name + " is off"
        text: "Settings › Assistant brings him back."
    }
    Loader {
        active: Butler.on
        width: parent.width
        height: parent.height - (widget.written ? foot.height : 0)
        sourceComponent: ButlerFace { moves: widget.live && (widget.bare && Popups.current !== "butler" || widget.preview); arrives: !widget.preview; presses: !widget.arranging && !widget.preview }
    }
    Item {
        id: foot
        visible: Butler.on && widget.written
        anchors.bottom: parent.bottom
        width: parent.width
        height: Theme.control + Theme.space2
        ListRow {
            anchors { fill: parent; leftMargin: Theme.space2; rightMargin: Theme.space2; bottomMargin: Theme.space2 }
            text: Butler.words
            detail: Butler.chat && widget.large ? "Open the chat" : ""
            enabled: Butler.chat
            onClicked: Butler.open()
        }
    }
}
