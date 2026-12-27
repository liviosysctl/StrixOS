// The lock screen: the login after a restart (shell/greeter), only the password asked. Like the
// login it shows the machine's theme (/run/strix/theme, the album of the machine, its plate and
// colours) and lays one picture over all screens, each showing its part; the column stands on the
// left, the word at the right. Every screen takes the password, the field shows what is typed.
// The lens thinks while the password is checked. The owl over the clock sleeps while nobody is there,
// shuts one eye while somebody types, is wide awake at the right password and has a red beak at a
// wrong one (Owl). After unlocking the desktop's theme comes back from ThemeFile.
// Locked by `loginctl lock-session` (Super Escape, hypridle) through ipc: lock lock. A shell that
// starts in a session that is locked already takes the lock back.
// What plays can be paused or skipped from the corner without unlocking. In the evening the last
// minute before the desktop turns off is counted there too.
// Restart and shut down ask once more (PowerRow); Escape takes the question back, then what is typed.
// The password goes to PAM, service strix-lock. Enter in the empty field asks the phone instead, where
// it is set up and at home (PhoneUnlock): PAM service strix-lock-phone, which the owner's finger
// answers. The password works meanwhile, and whoever types it is not asked twice.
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
    property string password: ""
    /// What is typed, the same on every screen
    property string typed: ""
    /// No key and no pointer for a minute and a half: the owl sleeps and the turret's question
    /// stands in the empty field. The compositor tells, so nothing runs here meanwhile
    readonly property bool idle: stillThere.isIdle
    IdleMonitor { id: stillThere; enabled: root.active; timeout: 90; respectInhibitors: false }
    /// Password fields with the keyboard, one per screen at most
    property int focused: 0
    property string error: ""
    property int tries: 0
    property bool busy: false
    /// The phone is asked for its owner's finger, and what came of it when it did not open
    property bool asking: false
    property string phoneSaid: ""
    readonly property string unasked: "The phone could not be asked"
    property bool byPhone: false
    /// Seconds until the next try after three wrong ones
    property int wait: 0
    /// The compositor shows the lock and the password field takes keys
    readonly property bool fieldReady: root.focused > 0 && !root.busy && root.wait === 0
    /// Unlocked: the lock fades away before the session shows again
    property bool leaving: false
    /// Locked: what lies below changes without motion meanwhile. Set by hand, since
    /// sessionLock.locked tells only when it begins, not when it ends (Quickshell 0.3)
    property bool active: false

    function unlocked() {
        stopAsking()
        root.leaving = false
        // The desktop's theme back while the lock still covers it, so the wallpaper changes unseen
        // and the colours stand at once
        Theme.settled = false
        if (root.themeFile) root.themeFile.reload()
        sessionLock.locked = false
        root.active = false
        Sounds.play("unlock")
    }

    /// `again`: the session is locked already, and nobody heard it lock just now
    function lock(again) {
        if (sessionLock.locked) return
        // The machine's theme, as at the login; without it the desktop's stays
        machineTheme.reload()
        try {
            Theme.settled = false
            Theme.apply(JSON.parse(machineTheme.text()))
        } catch (e) {
            console.warn("lock: no theme of the machine: " + e)
        }
        root.typed = ""
        root.error = ""
        root.tries = 0
        root.password = ""
        root.phoneSaid = ""
        root.byPhone = false
        root.leaving = false
        // How it stands with the phone may have changed since the last time
        PhoneLink.refresh()
        ways.no()
        caps.forget()
        // The sound first: what folds back as the lock comes up then says nothing over it (Sounds)
        if (!again) Sounds.play("lock")
        sessionLock.locked = true
        root.active = sessionLock.locked
    }

    function tryUnlock(text) {
        if (root.busy || root.wait > 0 || text === "") return
        root.password = text
        root.error = ""
        root.busy = pam.start()
        if (!root.busy) root.error = "The password could not be checked. Try again"
    }

    // A shell that fell over behind the lock left the session locked and nobody to open it. The one
    // that starts after it asks the compositor and takes the lock back; it opens nothing by itself
    Process {
        id: before
        property int tries: 0
        running: true
        command: ["hyprctl", "-j", "locked"]
        stdout: StdioCollector { onStreamFinished: if (/"locked":\s*true/.test(text)) root.lock(true) }
        // Its socket may not answer in time while everything starts at once
        onExited: code => { if (code !== 0 && before.tries < 5) askAgain.start() }
    }
    Timer {
        id: askAgain
        interval: 1000
        onTriggered: {
            before.tries += 1
            before.running = true
        }
    }

    function askPhone() {
        if (root.asking || root.busy || root.leaving || root.wait > 0 || !PhoneLink.unlocks || ways.asking !== "") return
        root.phoneSaid = ""
        root.error = ""
        root.asking = finger.start()
        if (!root.asking) root.phoneSaid = root.unasked
    }

    /// Escape, or a hand on the keys: the phone's question goes too
    function stopAsking() {
        if (!root.asking) return
        root.asking = false
        finger.abort()
        PhoneLink.call("unlock.over", { unlocked: false })
    }

    /// The theme the login shows, which strix-theme writes for the whole machine
    FileView {
        id: machineTheme
        path: "/run/strix/theme/tokens.json"
        // Read anew at every lock, so the text has to wait for each reload and not only for the first
        blockAllReads: true
        printErrors: false
    }

    IpcHandler {
        target: "lock"
        function lock(): void { root.lock() }
        function locked(): bool { return sessionLock.locked }
        function ready(): bool { return sessionLock.secure && root.fieldReady }
        function error(): string { return root.error || root.phoneSaid }
        function phone(): string { return root.asking ? "asked" : PhoneLink.unlocks ? "ready" : "" }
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
                // The phone may ask for a finger again from now on
                if (PhoneLink.status.unlock?.on) Quickshell.execDetached(["strix-unlock", "password"])
                return
            }
            root.tries += 1
            Sounds.play("error")
            if (root.tries >= 3) {
                root.wait = 30
                root.error = "Too many tries. I don't hate you."
            } else {
                root.error = "Wrong password"
            }
        }
    }

    PamContext {
        id: finger
        config: "strix-lock-phone"
        onCompleted: result => {
            root.asking = false
            if (result === PamResult.Success) {
                root.byPhone = true
                root.leaving = true
            } else if (root.phoneSaid === "") {
                root.phoneSaid = result === PamResult.Error ? root.unasked : "The phone did not answer"
            }
        }
    }
    Connections {
        target: PhoneLink
        function onUnlockOver(unlocked, why) { if (root.asking && !unlocked) root.phoneSaid = why }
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

    PowerAsk { id: ways }
    CapsLock { id: caps }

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

        // The compositor ended it by itself
        onSecureStateChanged: root.active = sessionLock.locked

        WlSessionLockSurface {
            id: surface
            color: Theme.background

            Shortcut {
                sequence: "Escape"
                enabled: ways.asking === "" && (root.typed !== "" || root.asking)
                onActivated: {
                    root.typed = ""
                    root.stopAsking()
                }
            }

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

                // One picture over all screens, as the login's one window in cage: this screen shows
                // the part where it stands; without a screen yet it fills this one
                Item {
                    id: canvas
                    readonly property var at: surface.screen
                    readonly property bool spans: !!at && root.span.width > 0
                    readonly property real ratio: at ? at.devicePixelRatio : 1
                    x: spans ? root.span.x - at.x : 0
                    y: spans ? root.span.y - at.y : 0
                    width: spans ? root.span.width : parent.width
                    height: spans ? root.span.height : parent.height

                    // The wallpaper settles from a little closer while the lock appears, decoded no larger
                    // than it is seen; where that is all of the plate, as the file is, which the lens
                    // and the desktop share (Background)
                    Wallpaper {
                        id: wall
                        anchors.fill: parent
                        readonly property bool whole: Math.max(width * canvas.ratio / 2560, height * canvas.ratio / 1440) >= 1
                        sourceSize: whole ? undefined : Qt.size(Math.ceil(width * canvas.ratio), Math.ceil(height * canvas.ratio))
                        NumberAnimation on scale { from: 1.04; to: 1; duration: Theme.durReveal; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    }

                    // The lens of the desktop, where it stands in the picture: it thinks while the
                    // password is checked
                    Lens {
                        area: wall
                        source: wall.source
                        visible: !!Theme.aboutPlate && !Theme.aboutPlate.light
                        mode: root.busy || root.asking ? "think" : "rest"
                    }

                    // The left of the picture darker, so the column reads on any plate
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.width * 0.5
                        // look: gradient because white type stands on a print here and has to be read on every one of them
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
                        Component.onCompleted: columnCut.play(owl.width / 2, owl.height / 2)

                        // The owl in the colours of the album shown, as wide as the date under it. It
                        // blinks now and then, sleeps while nobody is there, wakes at the first key or
                        // move, shuts one eye while a password is typed, and is wide awake at the right
                        // one while the lock fades
                        Owl {
                            id: owl
                            width: 212
                            mood: root.leaving ? "awake" : root.idle ? "asleep" : "watch"
                            blinks: true
                            typing: root.typed !== "" || root.busy
                            bad: root.error !== ""
                            Entrance { delay: 0 }
                            // A wrong password: it shuts its eyes for a moment while the field shakes
                            Connections {
                                target: root
                                function onTriesChanged() { if (root.tries > 0) owl.blink() }
                            }
                        }
                        Item { width: 1; height: Theme.space2 }

                        // The hour and the minute roll when they change; everything arrives one after the other. They stand in the
                        // light of the picture, as the clock on the desktop
                        Ticker { textStyle: "clock"; color: Theme.text; text: Qt.formatDateTime(clock.date, "HH"); layer.enabled: true; layer.effect: Letters { at: Qt.point(0.08, 0.42) } Entrance { delay: 0 } }
                        Ticker { textStyle: "clock"; color: Theme.text; text: Qt.formatDateTime(clock.date, "mm"); layer.enabled: true; layer.effect: Letters { at: Qt.point(0.08, 0.55) } Entrance { delay: Theme.stagger * 2 } }
                        Label { textStyle: "subtitle"; color: Theme.text; text: Qt.formatDateTime(clock.date, "dddd, d MMMM"); Entrance { delay: Theme.stagger * 4 } }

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
                                at: Qt.point(column.x + pass.x, column.y + pass.y)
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
                                        // The round groove of a SearchField, with its line of light
                                        ground: "FieldSoft.qml"
                                        size: Theme.control + Theme.space2
                                        // The password is being looked at, or the finger waited for
                                        WaitCells { visible: root.busy || root.asking; running: visible; width: Theme.icon }
                                        echoMode: TextInput.Password
                                        placeholderText: root.wait > 0 ? "Try again in " + root.wait + " s"
                                            : root.byPhone ? "Welcome back"
                                            : root.asking ? "Touch your phone"
                                            : root.idle ? "Are you still there?"
                                            : PhoneLink.unlocks ? "Enter for the phone, or password" : "Password"
                                        enabled: !root.busy && root.wait === 0
                                        error: root.error
                                        // The keyboard may be on any screen: what one field takes, all show
                                        Binding on text { value: root.typed }
                                        onTextChanged: {
                                            root.typed = text
                                            if (text === "") return
                                            root.phoneSaid = ""
                                            root.stopAsking()
                                        }
                                        // The surface gets the keyboard only once it is shown, and a disabled field
                                        // loses focus while PAM checks: take it back whenever it is missing
                                        Timer {
                                            interval: 150
                                            repeat: true
                                            running: sessionLock.locked && field.enabled && !field.field.activeFocus
                                            onTriggered: field.field.forceActiveFocus()
                                        }
                                        Connections {
                                            target: field.field
                                            function onActiveFocusChanged() { root.focused += field.field.activeFocus ? 1 : -1 }
                                        }
                                        Connections {
                                            target: field.field.Keys
                                            function onPressed(event) { caps.hear(event) }
                                        }
                                        Component.onDestruction: if (field.field.activeFocus) root.focused -= 1
                                        onAccepted: {
                                            if (root.typed === "") root.askPhone()
                                            root.tryUnlock(root.typed)
                                            root.typed = ""
                                        }
                                        Connections {
                                            target: root
                                            function onErrorChanged() { if (root.error !== "") field.shake() }
                                        }
                                    }
                                    // Why the phone did not open it: nothing shakes, the password works
                                    Label {
                                        x: Theme.space2
                                        width: parent.width - 2 * x
                                        visible: root.phoneSaid !== "" && !root.asking && root.error === ""
                                        wrapMode: Text.WordWrap
                                        textStyle: "caption"
                                        color: Theme.textMuted
                                        text: root.phoneSaid
                                    }
                                    PowerRow { width: parent.width; ask: ways; typed: root.typed !== ""; capsLock: caps.on }
                                }
                            }
                        }
                    }

                    Column {
                        anchors { right: parent.right; bottom: parent.bottom; margins: Theme.space8 }
                        spacing: Theme.space2

                        // The last minute before the desktop turns off (Evening)
                        EveningCount {
                            anchors.right: parent.right
                            side: Text.AlignRight
                            quiet: Theme.text
                            opacity: PhoneLink.turnsOffIn >= 0 ? 1 : 0
                            visible: opacity > 0
                            bottomPadding: Theme.space6
                            Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        }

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
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "skip-back"
                                    Accessible.name: "Previous track"
                                    enabled: !!root.player && root.player.canGoPrevious
                                    onClicked: root.player.previous()
                                }
                                PlayButton {
                                    width: Theme.control + Theme.space2
                                    playing: !!root.player && root.player.isPlaying
                                    enabled: !!root.player && root.player.canTogglePlaying
                                    onClicked: root.player.togglePlaying()
                                }
                                IconButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "skip-forward"
                                    Accessible.name: "Next track"
                                    enabled: !!root.player && root.player.canGoNext
                                    onClicked: root.player.next()
                                }
                            }
                            Item { width: 1; height: Theme.space4 }
                        }

                        Word { anchors.right: parent.right }
                    }
                }
            }
        }
    }
}
