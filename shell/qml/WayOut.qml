// The way out of a surface of the shell, one in the window of each: Escape, a click beside it, the
// focus on opening. The rule is in Front, which it tells when the surface opens and closes.
//   WayOut {
//       name: "clipboard"
//       open: root.open
//       windows: [overlay]
//       first: input.field
//       onAsked: root.show()
//       onDismissed: root.open = false
//   }
import QtQuick
import Quickshell
import Quickshell.Hyprland

Item {
    id: root

    /// What it is called, for Front and the tests; `names` where one window shows several (the bar),
    /// or none while there is nothing to open (no app in the tray)
    required property string name
    property var names: [root.name]
    /// The surface is open. It is set by the surface, never here: `dismissed` asks for it
    required property bool open
    /// The windows that belong to it: a click in any other place closes it. None: the surface is a
    /// window among the others, which stays until it is closed
    property var windows: []
    /// What has the keys when it opens, and again whenever nothing has them: a field that was
    /// switched off, a row that is gone. The window itself hears Escape in any case
    property Item first: null
    /// It stands in front of the windows, one at a time. False: a window among the others
    property bool floats: true
    /// A click beside it leaves it standing, and what opens over it only puts it aside for a while
    /// (the welcome, which is lost once it is closed)
    property bool stays: false
    /// It comes and goes without a sound: what one opens again and again without looking
    property bool quiet: false
    /// Up and Down walk through what can be chosen, as Tab does
    property bool arrows: false
    /// Only what is on the screen with the focus is asked to open (one window per screen)
    property bool here: true

    /// Close it
    signal dismissed()
    /// Another surface opened over one that stays: step aside until it is gone
    signal displaced()
    /// Open it (ipc front open)
    signal asked(string which)

    readonly property var window: QsWindow.window

    function leave() { root.dismissed() }
    function giveWay() {
        if (root.stays) root.displaced()
        else root.leave()
    }
    /// One step back, or out
    function back() {
        const step = Front.stepOf(root.window)
        if (step) step.take()
        else {
            root.leave()
            if (root.floats) Front.handBack()
        }
    }

    /// The next thing that takes the keys, with its ring to be seen
    function walk(forward) {
        const from = Window.activeFocusItem || root.first || root
        const next = from.nextItemInFocusChain(forward)
        if (next) next.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
    }

    visible: false
    Component.onCompleted: {
        Front.register(root)
        if (root.open) root.opened()
    }
    Component.onDestruction: Front.forget(root)

    function opened() {
        root.settled = false
        root.heard = root.keyed
        root.held = false
        if (root.floats) Front.entered(root)
        else Sounds.play("open")
    }
    onOpenChanged: {
        if (root.open) root.opened()
        else if (root.floats) Front.left(root)
        else Sounds.play("close")
    }

    Shortcut { sequence: "Escape"; enabled: root.open; onActivated: root.back(); onActivatedAmbiguously: root.back() }
    Shortcut { sequence: "Down"; enabled: root.open && root.arrows; onActivated: root.walk(true) }
    Shortcut { sequence: "Up"; enabled: root.open && root.arrows; onActivated: root.walk(false) }

    // Enter presses what has the focus, as Space does: the buttons of Qt know only Space. A field
    // and a list have an Enter of their own
    readonly property bool pressable: root.holder !== null && typeof root.holder.toggle === "function"
    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: root.open && root.pressable
        onActivated: {
            const button = root.holder
            if (button.checkable) { button.toggle(); button.toggled() }
            button.clicked()
        }
    }

    // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
    HyprlandFocusGrab {
        windows: root.alone ? [root.window] : root.windows
        active: root.open && root.windows.length > 0 && !root.loose
        onCleared: if (root.open && !root.stays) root.leave()
    }
    // When a surface goes that had the pointer or the keys, Hyprland gives them to the window
    // behind, grab or not: what this took the place of, once it has faded, would leave this one
    // open and deaf. It gives them to the grab again when the windows of the grab change, so the
    // others leave it for a moment; a window that has no others has to let go and grab anew. At once
    // where the keys were here before, so none falls into the gap, and not for ever: something may
    // rightly have them (a region that is being chosen for a picture)
    readonly property bool keyed: Window.active || root.windows.some(w => w && w.contentItem && w.contentItem.Window.active)
    readonly property bool deaf: root.open && root.windows.length > 0 && !root.keyed
    property bool alone: false
    property bool loose: false
    property int grabs: 0
    property bool heard: false
    /// It has had the keys for a moment since it opened. Until then Hyprland may move them about by
    /// itself: a grab that is let go and tried again gives them to the window under the pointer in
    /// between, which is nobody's wish to go there (Popups)
    property bool held: false
    Timer { interval: 250; running: root.open && root.heard && !root.held; onTriggered: root.held = true }
    onDeafChanged: {
        root.grabs = 0
        if (!root.deaf) root.heard = root.open
    }
    Timer {
        interval: root.heard && root.grabs === 0 ? 1 : 200 * (root.grabs + 1)
        running: root.deaf && root.grabs < 8
        repeat: true
        onTriggered: {
            if (root.windows.length > 1) {
                root.alone = true
                together.restart()
            } else {
                root.loose = true
                root.loose = false
            }
            root.heard = false
            root.grabs++
        }
    }
    Timer { id: together; interval: 30; onTriggered: root.alone = false }

    // ---------------------------------------------------------------- the focus
    /// `first` had the focus since the surface opened, or since nothing had it
    property bool settled: false
    onFirstChanged: root.settled = false
    /// What has the focus in this window. The root of the window means that nobody has: what had
    /// it is gone, and a key would reach nobody
    readonly property Item holder: Window.activeFocusItem
    readonly property bool lost: root.open && Window.active && (root.holder === null || root.holder === Window.contentItem)
    onLostChanged: if (root.lost) root.settled = false

    // The window gets the keyboard only once it is shown, and a field may be off for a while
    Timer {
        id: tries
        interval: 30
        repeat: true
        triggeredOnStart: true
        running: root.open && !root.settled && root.first !== null && root.first.enabled && root.first.visible
        onTriggered: {
            root.first.forceActiveFocus()
            if (root.first.activeFocus) root.settled = true
        }
    }
}
