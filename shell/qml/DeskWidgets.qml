// The widgets of the desktop on their grid (widgets/board/Board), over the plate. Every kind there
// is stands in widgets/Kinds, one file each beside it; the shelf shows them all.
// Pulling an edge or a corner sizes a widget, a drag where nothing in it takes the press moves it,
// at any time. Arranging puts widgets on, sets their options and takes them off: a right click on
// the desktop starts it, as do Super Shift W, "Arrange widgets" in the search, Settings › Themes and
// `widgets arrange` (ipc); Done, Escape or the same again ends it.
// The layout is ~/.config/strix/widgets.json, watched, so a change by hand or by a program
// shows at once: a list of entries with `id`, `type`, `screen`, `col`, `row`, `w`, `h` and `props`
// (written out in DeskBoard).
// Every screen has its grid and shows the entries that name it in `screen`; an entry without one,
// or of a screen that is not connected, stands on the first. The file, the arranging and the timer
// are the same for all screens (DeskBoard). `props` holds the options of a widget.
// An entry may bring a `source`, a QML file whose root is a Widget, and `props` for it: that is
// how a widget from outside comes onto the desktop. Until the file exists the desktop shows the
// system and what is playing, at the left edge of the first screen.
// (No brace in these lines: Quickshell looks for the imports of a folder only up to the first one.)
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix
import qs.widgets
import qs.widgets.board

Item {
    id: root

    /// The screen this grid stands on
    required property ShellScreen screen
    readonly property string screenName: screen ? screen.name : ""
    /// The first screen also shows what belongs to no screen that is connected
    readonly property bool first: screen === Quickshell.screens[0]

    /// Somebody can see the widgets: this screen shows no window in full screen and is not locked.
    /// While nobody can, nothing they read is read and nothing in them ticks
    readonly property bool seen: {
        const monitor = Hyprland.monitorFor(root.screen)
        const workspace = monitor ? monitor.activeWorkspace : null
        return !PhoneLink.locked && !(workspace && workspace.hasFullscreen)
    }

    /// The shelf stands here, or the options of a widget are open: there is something to type into
    readonly property bool shelfHere: DeskBoard.shelfOn === root.screenName || root.first && DeskBoard.screens.indexOf(DeskBoard.shelfOn) < 0
    readonly property bool types: DeskBoard.arranging && root.shelfHere || board.sheetFor !== "" || board.writing

    // The desktop takes no keys but for these moments. Its window belongs to Background, which leaves
    // the keys off; the widgets ask for them here, with the grab the other panels use
    readonly property var window: root.QsWindow.window
    function keys() {
        if (root.window) root.window.WlrLayershell.keyboardFocus = root.types ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        grab.active = root.types
        // Who writes in a widget has the keys there already
        if (root.types && !board.writing) board.forceActiveFocus()
    }
    onTypesChanged: keys()
    onWindowChanged: keys()
    HyprlandFocusGrab {
        id: grab
        windows: root.window ? [root.window] : []
        // A press elsewhere (a window, the bar) ends the typing, not what was arranged
        onCleared: { board.sheetFor = ""; board.writing = false }
    }

    // A panel of the bar or a surface of the shell takes the keys with a grab of its own; once it is
    // gone they come back here, or Escape would no longer end the arranging
    readonly property bool covered: Front.top !== null
    onCoveredChanged: if (!covered && root.types) again.restart()
    Timer { id: again; interval: 400; onTriggered: if (!root.covered) root.keys() }

    // A right click on the desktop, or on a widget, starts and ends the arranging
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: DeskBoard.arrange(root.screenName)
    }

    // Where they stand, for the clock on the plate
    readonly property var ground: board.places.ground.map(c => ({ x: root.x + c.col * board.step, y: root.y + c.row * board.step, w: c.w * board.step, h: c.h * board.step }))
    onGroundChanged: DeskBoard.covers(root.screenName, ground)

    Board {
        id: board
        anchors.fill: parent
        focus: true
        arranging: DeskBoard.arranging
        shelfHere: root.shelfHere
        live: root.seen
        layout: DeskBoard.on(root.screenName, root.first)
        onChanged: layout => DeskBoard.keep(root.screenName, root.first, layout)
        onDone: DeskBoard.arranging = false
    }

    Connections {
        target: DeskBoard
        // In the largest size that finds room; on a full desktop one makes room first
        function onPlacing(screen, type) {
            if (screen !== root.screenName && !(root.first && DeskBoard.screens.indexOf(screen) < 0)) return
            const kind = Kinds.of(type)
            const sizes = kind ? kind.sizes.map(name => Kinds.sizes[name]).sort((a, b) => b.w * b.h - a.w * a.h) : []
            if (!sizes.some(size => board.places.place(type, size.w, size.h) !== "")) DeskBoard.arrange(root.screenName)
        }
    }
}
