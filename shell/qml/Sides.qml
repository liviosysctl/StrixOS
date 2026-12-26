// The pieces at the left and at the right side of every screen (EdgePiece): thin tabs in the gap beside
// the windows. Under the pointer they fill the gap and say what they are for; a press at the left shows
// all windows (Overview), one at the right the messages (Notifications), as the bell of the bar does.
import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Wayland
import Strix

Scope {
    id: root

    /// What the left one opens (Overview), and the window of the messages (Notifications)
    required property var overview
    required property var messages

    component Side: PanelWindow {
        id: win
        required property int side
        property string name
        property string hotkey
        /// What it opened is open
        property bool open: false
        signal pressed()

        WlrLayershell.namespace: "strix-side"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        implicitWidth: Theme.space2
        implicitHeight: piece.restSpan + 2 * Theme.space6 + 2 * piece.hollow
        mask: Region { item: strip }

        // Up to the very edge of the screen, where the pointer stops by itself
        T.AbstractButton {
            id: strip
            readonly property bool open: win.open
            anchors { top: parent.top; bottom: parent.bottom; topMargin: piece.hollow; bottomMargin: piece.hollow }
            width: parent.width
            hoverEnabled: true
            focusPolicy: Qt.NoFocus
            text: win.name
            onClicked: win.pressed()
            onHoveredChanged: if (hovered) Hotkeys.load()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            Hint { of: strip; text: win.name; keys: Hotkeys.of(win.hotkey); side: win.side === Edges.Left ? Edges.Right : Edges.Left }
        }
        EdgePiece {
            id: piece
            side: win.side
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: win.side === Edges.Left ? parent.left : undefined
            anchors.right: win.side === Edges.Right ? parent.right : undefined
            out: strip.hovered || win.open
            span: restSpan + 2 * Theme.space5
            reach: Theme.space2
        }
    }

    Variants {
        model: Quickshell.screens
        Side {
            required property var modelData
            screen: modelData
            side: Edges.Left
            anchors.left: true
            name: "All windows"
            hotkey: "overview-key"
            onPressed: { Popups.close(); root.overview.show() }
        }
    }
    Variants {
        model: Quickshell.screens
        Side {
            id: right
            required property var modelData
            screen: modelData
            side: Edges.Right
            anchors.right: true
            name: "Notifications"
            hotkey: "notifications"
            open: Popups.shows("notifications", modelData.name)
            onPressed: Popups.toggle("notifications", modelData.name)
            Binding { target: root.messages; property: "tab"; value: right; when: right.open }
        }
    }
}
