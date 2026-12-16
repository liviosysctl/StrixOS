// The theme picker (AlbumPicker in StrixUI) over the dimmed desktop: the albums as slanted cards
// to leaf through, under them the plates of the album that is looked at. Nocturne is one album,
// the gods are another, and the themes from theme repositories are a third while there are any.
// Leafing changes nothing; Enter, the button or a press on the middle card applies.
// The session's theme service (strix-theme session, Backend "theme") runs the cycle and the
// choice. A plate of an album sets the machine's theme to the plate's, which the boot splash
// follows too, and shows the plate; a god (and a theme from a repository) is the machine's theme
// with its own plate.
//
// Super G opens it (ipc: theme picker). Left and Right leaf through the albums, Up and Down
// through the plates, Enter applies, K keeps, L turns dark to light and back, Esc closes.
// It holds its pictures only while it is open.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    /// The service's state: theme, album, plate, keep, remaining, themes
    property var state: null
    property string error: ""
    property int remaining: 0
    /// Open, or still fading out: the wallpaper behind changes without its reveal meanwhile
    readonly property bool present: presence.present
    /// A plate is being applied: the reveal runs and the service has not answered yet
    property bool applying: false
    property bool answered: false

    /// The themes from theme repositories, as an album beside the built-in ones: each theme a
    /// plate with its own picture
    readonly property var outside: {
        const all = (root.state && root.state.themes) || []
        const plates = all.filter(t => Theme.order.indexOf(t.id) < 0).map(t => ({
            id: t.id, title: t.name, short: t.description || "", credit: "", theme: t.id, lens: [0.5, 0.5], light: false,
            address: "file://" + t.dir + "/wallpaper.jpg"
        }))
        return plates.length ? [{ id: "outside", name: "From repositories", description: "Themes of the connected theme repositories", plates: plates }] : []
    }
    onOutsideChanged: Theme.moreAlbums = root.outside

    function take(s) {
        if (!s) return
        root.state = s
        root.remaining = s.remaining
    }

    function refresh() {
        service.call("state", {}, s => root.take(s))
    }

    function show() {
        root.error = ""
        root.applying = false
        reveal.clear()
        picker.look(Math.max(0, Theme.albumOrder.indexOf(Theme.album)))
        root.open = true
        root.refresh()
    }

    /// Applies a plate of an album: its picture grows as a circle from `from`, then the picker
    /// fades once the service has answered too (Theme apply in motion.md)
    function apply(album, plate, from) {
        if (root.applying || !Theme.albums[album]) return
        root.error = ""
        const x = Theme.plateOf(album, plate)
        root.applying = true
        root.answered = false
        reveal.play(from || Qt.point(reveal.width / 2, reveal.height / 2), Theme.plateFile(album, x.id))
        const after = s => {
            root.take(s)
            root.answered = true
            root.done()
        }
        // A god and a theme from a repository are the machine's theme with its own plate
        if (x.id === x.theme) {
            service.call("set", { theme: x.theme }, after)
            return
        }
        // A plate of an album: the machine's theme follows the plate first, so the boot splash
        // and the next session show its colours too, then the session shows the plate
        const show = () => service.call("plate", { album: album, plate: x.id }, after)
        if (root.state && root.state.system.split(":")[0] !== x.theme) service.call("set", { theme: x.theme }, show)
        else show()
    }

    /// By the name of a theme, an album ("album:nocturne") or a plate ("nocturne/venice")
    function choose(id, from) {
        if (id.startsWith("album:")) {
            const album = id.slice(6)
            if (Theme.albums[album]) root.apply(album, album === Theme.album ? Theme.plate : Theme.albums[album].plates[0].id, from)
        } else if (id.indexOf("/") > 0) {
            root.apply(id.split("/")[0], id.split("/")[1], from)
        } else {
            const album = Theme.albumOfTheme(id)
            if (album) root.apply(album, id, from)
            else {
                root.applying = false
                service.call("set", { theme: id }, s => root.take(s))
            }
        }
    }

    function done() {
        if (!root.applying || !root.answered || reveal.busy) return
        root.applying = false
        root.open = false
    }

    function variant(kind) {
        service.call("variant", { variant: kind }, s => root.take(s))
    }

    function keep(on) {
        service.call("keep", { keep: on }, s => root.take(s))
    }

    Backend {
        id: service
        service: "theme"
        onEvent: (name, data) => { if (name === "changed") root.take(data) }
        onFailed: (method, message) => {
            root.error = message
            if (root.applying) {
                root.applying = false
                reveal.clear()
            }
            console.warn("Strix theme: " + method + ": " + message)
        }
        onConnectedChanged: if (connected) root.refresh()
    }

    // The time to the next turn, between two answers of the service. Only the open picker shows
    // it; show() asks the service again
    Timer {
        interval: 1000
        repeat: true
        running: root.open && root.state !== null
        onTriggered: {
            if (root.remaining > 0) root.remaining -= 1
            else root.refresh()
        }
    }

    IpcHandler {
        target: "theme"
        function picker(): void { if (root.open) root.open = false; else root.show() }
        function keep(): void { root.keep(!(root.state && root.state.keep)) }
        function variant(): void { root.variant(root.state && root.state.variant === "light" ? "dark" : "light") }
        // With the picker open the reveal starts from its middle, else from the screen's middle
        function set(id: string): void { root.choose(id, null) }
        function next(): void { service.call("next", {}, s => root.take(s)) }
        function isOpen(): bool { return root.open }
        function current(): string { return root.state ? root.state.theme : "" }
        function kept(): bool { return !!(root.state && root.state.keep) }
        /// Leafs to an album and, with a name, to one of its plates; nothing is applied
        function look(album: string, plate: string): void {
            if (!Theme.albums[album]) return
            picker.look(Theme.albumOrder.indexOf(album))
            if (plate) picker.plate = Theme.plateOf(album, plate).id
        }
        /// What the picker looks at: album/plate
        function shown(): string { return picker.album + "/" + picker.plate }
        function ready(): bool { return root.open && picker.activeFocus && root.state !== null }
    }

    HyprlandFocusGrab {
        windows: [overlay]
        active: root.open
        onCleared: root.open = false
    }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-theme-picker"
        WlrLayershell.layer: WlrLayer.Overlay
        // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        // Opens with a fade; after a plate is applied it fades over the desktop, which already
        // shows the new plate
        Presence {
            id: presence
            open: root.open
            leaveDuration: Theme.durBase
            // Gone from the screen, it lets go of every picture
            onPresentChanged: if (!present) reveal.clear()
        }

        Item {
            id: scene
            anchors.fill: parent
            opacity: presence.shown

            // The picker is opaque, so the compositor draws nothing behind it. Behind the cards
            // the plate that is looked at, dimmed and decoded small: two layers that fade into
            // each other as the choice changes
            Rectangle { anchors.fill: parent; color: Theme.background }
            Item {
                id: backdrop
                anchors.fill: parent
                readonly property url wanted: presence.present ? Theme.plateFile(picker.album, picker.plate) : ""
                property bool upper: false
                onWantedChanged: rest.restart()
                // Leafing fast does not load every plate on the way
                Timer {
                    id: rest
                    interval: Theme.durBase
                    onTriggered: {
                        if (backdrop.wanted.toString() === "") {
                            lower.source = ""
                            over.source = ""
                            return
                        }
                        if (backdrop.upper) lower.source = backdrop.wanted
                        else over.source = backdrop.wanted
                        backdrop.upper = !backdrop.upper
                    }
                }
                Wallpaper { id: lower; anchors.fill: parent; dim: true; sourceSize: Qt.size(0, 720) }
                Wallpaper {
                    id: over
                    anchors.fill: parent
                    dim: true
                    sourceSize: Qt.size(0, 720)
                    opacity: backdrop.upper ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
                }
            }

            AlbumPicker {
                id: picker
                anchors.fill: parent
                enabled: !root.applying
                transform: Translate { y: Theme.space3 * (1 - presence.shown) }
                kept: !!(root.state && root.state.keep)
                nextIn: root.remaining
                onApplied: (album, plate, from) => root.apply(album, plate, from)
                onKeptToggled: kept => root.keep(kept)
                onVariantChosen: kind => root.variant(kind)
                onClosed: root.open = false
                // Takes the keyboard while the picker is open
                Timer {
                    interval: 150
                    repeat: true
                    running: root.open && !picker.activeFocus
                    onTriggered: picker.forceActiveFocus()
                }
            }

            // What the service could not do
            Label {
                visible: root.error !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.space4
                textStyle: "caption"
                color: Theme.error
                text: root.error
            }

            // The chosen plate, growing from its card over everything
            CircleReveal {
                id: reveal
                anchors.fill: parent
                onFinished: root.done()
            }

            // Nothing to click while the plate is applied
            MouseArea { anchors.fill: parent; enabled: root.applying }
        }
    }
}
