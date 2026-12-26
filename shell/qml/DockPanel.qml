// A panel that grows out of a tool of the dock, like the media player out of the title. It stands in
// the window of the dock, one at a time with everything that drops out of the bar (Popups):
//   DockPanel { name: "night"; from: moonTool; NightPanel {} }
//   DockTool { id: moonTool; panel: "night"; … }
// The name is the one Popups knows it by, `from` the tool in the dock. What it shows is made when it
// opens and gone once it has faded; it is as large as it wants to be (implicitWidth, implicitHeight;
// the window of the dock has room for 760 by 480).
// A content with a property `first` says which of its parts has the keys when it opens. Escape, a
// click beside it, Super and the arrows are taken care of here.
// ipc: dock open NAME, dock close.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    required property string name
    /// The tool it grows from
    required property Item from
    /// Off while there is nothing to show; one that is open closes then
    property bool available: true
    default property Component content

    readonly property var window: QsWindow.window
    readonly property string screen: window && window.screen ? window.screen.name : ""
    readonly property bool open: root.available && root.screen !== "" && Popups.shows(root.name, root.screen)
    readonly property alias present: presence.present
    readonly property alias hovered: hover.hovered
    /// What it shows, while it is there
    readonly property alias item: body.item

    /// The middle of the tool in the window, where it stands once the dock is out
    readonly property real source: window && window.dock ? (window.width - window.dock.openWidth) / 2 + window.dock.inset + from.x + from.width / 2 : 0

    onWindowChanged: if (root.window && root.window.adopt) root.window.adopt(root)
    Component.onDestruction: if (root.window && root.window.forget) root.window.forget(root)
    onAvailableChanged: if (!root.available) Popups.leave([root.name], root.screen)
    onOpenChanged: {
        if (!root.open) return
        root.window.panel = root
        Qt.callLater(root.engrave)
    }
    function engrave() { if (root.open) cut.play(root.source - root.x, root.height) }

    visible: presence.present
    width: body.width
    height: body.height
    x: window ? Math.round(Math.max(0, Math.min(window.width - width, source - width / 2))) : 0
    y: window && window.dock ? window.height - window.dock.openHeight - Theme.space2 - height : 0
    opacity: presence.shown

    Presence { id: presence; open: root.open; duration: Theme.durSlow }

    // It grows out of its tool and is cut in from there like an engraving
    layer.enabled: cut.running
    layer.effect: cut.effect
    Engrave { id: cut; hold: Theme.durFast }
    transform: Scale {
        origin.x: root.source - root.x
        origin.y: root.height + Theme.space2
        xScale: 0.6 + 0.4 * presence.shown
        yScale: 0.6 + 0.4 * presence.shown
    }

    HoverHandler { id: hover }
    // The keys go to Popups from the dock and from the panel, whichever was clicked
    focus: true
    Keys.onPressed: event => Popups.key(event)

    WayOut {
        name: root.name
        names: root.available ? [root.name] : []
        open: root.open
        windows: [root.window].concat(Popups.sides)
        first: body.item ? body.item.first || body.item : root
        arrows: true
        here: root.screen === Popups.here()
        onAsked: Popups.show(root.name, root.screen)
        onDismissed: Popups.leave([root.name], root.screen)
    }

    Loader {
        id: body
        active: presence.present
        sourceComponent: root.content
    }
}
