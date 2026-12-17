// The lock screen (LockScreen in StrixUI, left layout). Its plate spans all screens, each shows its
// part, as at the login after a restart (shell/greeter, one window over every screen in cage).
// Every lock shows another plate of the album
// than the desktop and the lock before (in the album of the gods, another god), with the lens where
// the desktop has it, which thinks while the password is checked. The password and the way out
// stand on a plate of frosted glass. After unlocking the desktop's plate comes back from ThemeFile.
// Locked by `loginctl lock-session` (Super Escape, hypridle) through ipc: lock lock.
// What plays can be paused or skipped from the corner without unlocking.
// The password goes to PAM, service strix-lock.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.Pam
import Strix

Scope {
    id: root

    /// ThemeFile of the shell, read again after unlocking
    property var themeFile
    property string lastPlate: ""
    property string password: ""
    property string error: ""
    property int tries: 0
    property bool busy: false
    /// Seconds until the next try after three wrong ones
    property int wait: 0
    /// The compositor shows the lock and the password field takes keys
    property bool fieldReady: false
    /// Unlocked: the lock fades away before the session shows again
    property bool leaving: false
    /// Locked: what lies below changes without motion meanwhile
    readonly property bool active: sessionLock.locked

    function unlocked() {
        root.leaving = false
        // The desktop's theme back while the lock still covers it, so the wallpaper changes unseen
        if (root.themeFile) root.themeFile.reload()
        sessionLock.locked = false
        Sounds.play("unlock")
    }

    function lock() {
        if (sessionLock.locked) return
        // Another plate of the album on the desktop, in its colours: in the album of the gods,
        // another god
        const album = Theme.albums[Theme.album]
        const choices = album ? album.plates.filter(p => p.id !== Theme.plate && p.id !== root.lastPlate) : []
        if (choices.length > 0) {
            const plate = choices[Math.floor(Math.random() * choices.length)]
            root.lastPlate = plate.id
            Theme.show(Theme.album, plate.id)
        }
        root.error = ""
        root.tries = 0
        root.password = ""
        root.leaving = false
        sessionLock.locked = true
        Sounds.play("lock")
    }

    function tryUnlock(text) {
        if (root.busy || root.wait > 0 || text === "") return
        root.password = text
        root.busy = true
        root.error = ""
        pam.start()
    }

    IpcHandler {
        target: "lock"
        function lock(): void { root.lock() }
        function locked(): bool { return sessionLock.locked }
        function ready(): bool { return sessionLock.secure && root.fieldReady }
        function error(): string { return root.error }
    }

    PamContext {
        id: pam
        config: "strix-lock"
        onPamMessage: {
            if (responseRequired) respond(root.password)
        }
        onCompleted: result => {
            root.busy = false
            root.password = ""
            if (result === PamResult.Success) {
                root.leaving = true
                return
            }
            root.tries += 1
            Sounds.play("error")
            if (root.tries >= 3) {
                root.wait = 30
                root.error = "Too many tries"
            } else {
                root.error = "Wrong password"
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.wait > 0
        onTriggered: {
            root.wait -= 1
            if (root.wait === 0) {
                root.tries = 0
                root.error = ""
            }
        }
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    /// What plays, or played last: it can be paused or skipped without unlocking
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) || Mpris.players.values[0] || null

    /// All screens together, in the compositor's coordinates: the plate spans them
    readonly property rect span: {
        const screens = Quickshell.screens
        if (screens.length === 0) return Qt.rect(0, 0, 0, 0)
        let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity
        for (const s of screens) {
            left = Math.min(left, s.x)
            top = Math.min(top, s.y)
            right = Math.max(right, s.x + s.width)
            bottom = Math.max(bottom, s.y + s.height)
        }
        return Qt.rect(left, top, right - left, bottom - top)
    }

    WlSessionLock {
        id: sessionLock

        WlSessionLockSurface {
            id: surface
            color: Theme.background

            // Unlocking: everything grows a little and fades, then the session comes back. The
            // stage of the lock: a press runs across its buttons
            Stage {
                id: scene
                anchors.fill: parent
                opacity: root.leaving ? 0 : 1
                scale: root.leaving ? 1.03 : 1
                Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIn } }
                Behavior on opacity {
                    SequentialAnimation {
                        NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIn }
                        ScriptAction { script: if (root.leaving) root.unlocked() }
                    }
                }

                // The wallpaper settles from a little closer while the lock appears. One picture over
                // all screens: this one shows the part where it stands. Decoded at the size of all
                // of them; without a screen yet it fills this one
                Wallpaper {
                    id: wall
                    readonly property var at: surface.screen
                    readonly property bool spans: !!at && root.span.width > 0
                    readonly property real ratio: at ? at.devicePixelRatio : 1
                    x: spans ? root.span.x - at.x : 0
                    y: spans ? root.span.y - at.y : 0
                    width: spans ? root.span.width : parent.width
                    height: spans ? root.span.height : parent.height
                    sourceSize: Qt.size(Math.ceil(width * ratio), Math.ceil(height * ratio))
                    NumberAnimation on scale { from: 1.04; to: 1; duration: Theme.durReveal; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

                    // The lens of the desktop, where it stands in the picture over all screens: it
                    // thinks while the password is checked. The gods carry their ring in the picture
                    Lens {
                        area: wall
                        source: wall.source
                        visible: !!Theme.aboutPlate && !Theme.aboutPlate.light
                        mode: root.busy ? "think" : "rest"
                    }
                }

                // The left of the plate darker, so the column reads on any plate
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: parent.width * 0.5
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.alpha(Theme.background, 0.62) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }

                // Beside the column, which would lay it out
                Engrave { id: columnCut; target: column; duration: Theme.durReveal + Theme.durSlow }

                Column {
                    id: column
                    anchors { left: parent.left; leftMargin: Theme.space8 * 2; verticalCenter: parent.verticalCenter }
                    spacing: Theme.space3
                    width: 320
                    // The column is cut in from the owl like an engraving while its parts arrive
                    layer.enabled: columnCut.running
                    layer.effect: columnCut.effect
                    Component.onCompleted: columnCut.play(64, 64)

                    // The owl of the god shown, which blinks now and then and at a wrong password
                    Owl {
                        id: owl
                        dir: Quickshell.env("STRIX_LOGOS") || ""
                        width: 128
                        height: 128
                        Entrance { delay: 0 }
                        // A wrong password: it shuts its eyes while the field shakes
                        Connections {
                            target: root
                            function onTriesChanged() { if (root.tries > 0) owl.blink() }
                        }
                    }
                    Timer {
                        // The first blink once everything has arrived, then every 6 to 12 seconds
                        interval: Theme.durReveal + 400
                        repeat: true
                        running: sessionLock.locked && !root.leaving
                        onRunningChanged: if (running) interval = Theme.durReveal + 400
                        onTriggered: {
                            owl.blink()
                            interval = 6000 + Math.random() * 6000
                        }
                    }
                    Item { width: 1; height: Theme.space2 }

                    // The hour and the minute roll when they change; everything arrives one after the other
                    Ticker { textStyle: "clock"; color: Theme.text; text: Qt.formatDateTime(clock.date, "HH"); Entrance { delay: 0 } }
                    Ticker { textStyle: "clock"; color: Theme.textMuted; text: Qt.formatDateTime(clock.date, "mm"); Entrance { delay: Theme.stagger * 2 } }
                    Label { textStyle: "subtitle"; color: Theme.text; text: Qt.formatDateTime(clock.date, "dddd, d MMMM"); Entrance { delay: Theme.stagger * 4 } }
                    Label {
                        Entrance { delay: Theme.stagger * 5 }
                        textStyle: "aside"
                        color: Theme.textMuted
                        readonly property int hour: clock.date.getHours()
                        text: (hour < 5 ? "good night" : hour < 12 ? "good morning" : hour < 18 ? "good afternoon" : "good evening")
                            + (Quickshell.env("USER") ? ", " + Quickshell.env("USER") : "")
                    }

                    Item { width: 1; height: Theme.space4 }

                    // The password and the way out, on a plate of frosted glass
                    Item {
                        id: pass
                        width: parent.width
                        height: passPlate.height
                        Entrance { delay: Theme.stagger * 7 }
                        Frost {
                            anchors.fill: parent
                            source: wall.source
                            area: wall
                            at: Qt.point(column.x + pass.x - wall.x, column.y + pass.y - wall.y)
                            radius: passPlate.radius
                        }
                        Surface {
                            id: passPlate
                            width: parent.width
                            height: passColumn.implicitHeight + 2 * inset
                            inset: Theme.space2
                            Column {
                                id: passColumn
                                x: passPlate.inset
                                y: passPlate.inset
                                width: parent.width - 2 * passPlate.inset
                                spacing: Theme.space2
                                TextField {
                                    id: field
                                    width: parent.width
                                    echoMode: TextInput.Password
                                    placeholderText: root.wait > 0 ? "Try again in " + root.wait + " s" : "Password"
                                    enabled: !root.busy && root.wait === 0
                                    error: root.error
                                    // The surface gets the keyboard only once it is shown, and a disabled field
                                    // loses focus while PAM checks: take it back whenever it is missing
                                    Timer {
                                        interval: 150
                                        repeat: true
                                        running: sessionLock.locked && field.enabled && !field.field.activeFocus
                                        onTriggered: field.field.forceActiveFocus()
                                    }
                                    Binding { target: root; property: "fieldReady"; value: field.field.activeFocus && field.enabled }
                                    onAccepted: {
                                        root.tryUnlock(field.text)
                                        field.text = ""
                                    }
                                    Connections {
                                        target: root
                                        function onErrorChanged() { if (root.error !== "") field.shake() }
                                    }
                                }
                                Row {
                                    anchors.right: parent.right
                                    spacing: Theme.space1
                                    IconButton { iconName: "moon"; onClicked: Quickshell.execDetached(["systemctl", "suspend"]) }
                                    IconButton { iconName: "rotate-cw"; onClicked: Quickshell.execDetached(["systemctl", "reboot"]) }
                                    IconButton { iconName: "power"; danger: true; onClicked: Quickshell.execDetached(["systemctl", "poweroff"]) }
                                }
                            }
                        }
                    }
                }

                Column {
                    anchors { right: parent.right; bottom: parent.bottom; margins: Theme.space8 }
                    spacing: Theme.space2

                    // The music, quietly in the corner: title, artist and the three controls
                    Column {
                        visible: !!root.player
                        anchors.right: parent.right
                        spacing: Theme.space1
                        Entrance { delay: Theme.stagger * 6 }
                        Label {
                            anchors.right: parent.right
                            width: Math.min(implicitWidth, 320)
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            textStyle: "aside"
                            color: Theme.text
                            text: root.player ? root.player.trackTitle || root.player.identity : ""
                        }
                        Label {
                            anchors.right: parent.right
                            width: Math.min(implicitWidth, 320)
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            visible: text !== ""
                            textStyle: "caption"
                            color: Theme.textMuted
                            text: root.player ? root.player.trackArtist || "" : ""
                        }
                        Row {
                            anchors.right: parent.right
                            spacing: Theme.space1
                            IconButton {
                                iconName: "skip-back"
                                enabled: !!root.player && root.player.canGoPrevious
                                onClicked: root.player.previous()
                            }
                            IconButton {
                                iconName: root.player && root.player.isPlaying ? "pause" : "play"
                                enabled: !!root.player && root.player.canTogglePlaying
                                onClicked: root.player.togglePlaying()
                            }
                            IconButton {
                                iconName: "skip-forward"
                                enabled: !!root.player && root.player.canGoNext
                                onClicked: root.player.next()
                            }
                        }
                        Item { width: 1; height: Theme.space4 }
                    }

                    Wordmark { anchors.right: parent.right }
                }
            }
        }
    }
}
