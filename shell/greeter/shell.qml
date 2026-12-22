// The login of Strix (12-desktop, step 11): greetd runs it as the user greeter, in cage, before
// anyone is logged in. It looks like the lock screen (LockScreen in StrixUI, left layout) in the
// machine's theme, with the lens and the fields on a plate of frosted glass, asks for the name
// and the password, and starts the same Hyprland session
// through UWSM that tuigreet started before.
//
//   cage -s -- qs -c strix-greeter
//
// Enter in the name goes to the password, Enter in the password logs in. Escape empties the
// password, then goes back to the name. Restart and shut down ask once more. The last name is kept
// in GREETER_STATE (a folder of the greeter user). Five minutes without a key or a movement
// and the screen goes black, with the backlight off (GREETER_BRIGHTNESSCTL); the first key or
// movement brings both back.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import Strix
import Strix.Shell

ShellRoot {
    id: root

    property string error: ""
    property bool busy: false
    /// The right password: the session takes over
    property bool leaving: false
    property string password: ""
    /// A field of the window takes keys
    property bool fieldReady: false
    readonly property string stateDir: Quickshell.env("GREETER_STATE") || ""
    readonly property var session: (Quickshell.env("GREETER_SESSION") || "uwsm start -e -D Hyprland hyprland.desktop").split(" ")

    function login() {
        if (root.busy || user.text === "") return
        root.error = ""
        root.busy = true
        root.password = pass.text
        pass.text = ""
        Greetd.createSession(user.text)
    }

    ThemeFile {}

    // The name of the last login
    FileView {
        id: last
        path: root.stateDir !== "" ? root.stateDir + "/last-user" : ""
        printErrors: false
        onLoaded: if (user.text === "") user.text = text().trim()
    }

    Connections {
        target: Greetd
        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) {
                Greetd.respond(root.password)
                root.password = ""
            } else if (error) {
                root.error = message
            }
        }
        function onAuthFailure(message) {
            root.busy = false
            root.error = "Wrong name or password"
            pass.shake()
            owl.blink()
        }
        function onError(error) {
            // After a wrong password Quickshell ends the session itself and greetd answers that
            // with an error of its own: keep the message about the password
            root.busy = false
            if (root.error === "") root.error = error
        }
        function onReadyToLaunch() {
            root.leaving = true
            if (root.stateDir !== "") last.setText(user.text + "\n")
            Greetd.launch(root.session, [], true)
        }
    }

    IpcHandler {
        target: "greeter"
        function state(): string { return GreetdState.toString(Greetd.state) }
        function error(): string { return root.error }
        function ready(): bool { return root.fieldReady }
    }

    PowerAsk { id: ways }
    CapsLock { id: caps }
    Connections { target: user.field.Keys; function onPressed(event) { caps.hear(event) } }
    Connections { target: pass.field.Keys; function onPressed(event) { caps.hear(event) } }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // No key and no pointer for a minute and a half: the owl sleeps, as on the lock screen
    IdleMonitor { id: stillThere; timeout: 90 }

    // Nobody at the machine: dark until someone is (cage tells idle like any compositor)
    IdleMonitor {
        id: idle
        timeout: 300
        onIsIdleChanged: {
            const tool = Quickshell.env("GREETER_BRIGHTNESSCTL") || ""
            if (tool !== "")
                Quickshell.execDetached(isIdle ? [tool, "--quiet", "--save", "set", "0"] : [tool, "--quiet", "--restore"])
        }
    }

    FloatingWindow {
        id: window
        color: Theme.background
        title: "Strix"

        Shortcut {
            sequence: "Escape"
            enabled: ways.asking === "" && pass.field.activeFocus
            onActivated: {
                if (pass.text !== "") { pass.text = ""; return }
                user.field.forceActiveFocus()
                user.field.selectAll()
            }
        }

        // cage gives the window its size only after it exists, and the blurred picture kept the
        // first, tiny one stretched over the screen: draw it again once the size has settled
        Loader {
            id: wallpaper
            anchors.fill: parent
            sourceComponent: Wallpaper { }
            onWidthChanged: settle.restart()
            onHeightChanged: settle.restart()
        }
        Timer {
            id: settle
            interval: 80
            onTriggered: { wallpaper.active = false; wallpaper.active = true }
        }

        // The left of the plate darker, so the column reads on any plate, as on the lock screen
        Rectangle {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: parent.width * 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.alpha(Theme.background, 0.62) }
                GradientStop { position: 1; color: "transparent" }
            }
        }

        // The lens of the desktop; it thinks while the login is checked. The gods carry their ring
        // in the picture
        Lens {
            area: wallpaper
            source: wallpaper.item ? wallpaper.item.source : ""
            visible: !!Theme.aboutPlate && !Theme.aboutPlate.light && !!wallpaper.item
            mode: root.busy ? "think" : "rest"
            Brow { looks: root.busy && parent.visible; arrival: Theme.durSlow }
        }

        Column {
            id: column
            anchors { left: parent.left; leftMargin: Theme.space8 * 2; verticalCenter: parent.verticalCenter }
            spacing: Theme.space3
            width: 320

            // The mark in the colours of the machine's god, as wide as the hour under it, with the
            // owl of the lock screen
            Owl {
                id: owl
                width: 104
                height: 104
                mood: root.leaving ? "awake" : stillThere.isIdle ? "asleep" : "watch"
                blinks: true
            }
            Item { width: 1; height: Theme.space2 }

            // As on the lock screen: hour over minute, as close as the lines of the clock style
            Ticker { textStyle: "clock"; color: Theme.text; text: Qt.formatDateTime(clock.date, "HH") }
            Ticker { textStyle: "clock"; color: Theme.textMuted; text: Qt.formatDateTime(clock.date, "mm") }
            Label { textStyle: "subtitle"; color: Theme.text; text: Qt.formatDateTime(clock.date, "dddd, d MMMM") }
            Label {
                textStyle: "aside"
                color: Theme.textMuted
                readonly property int hour: clock.date.getHours()
                text: hour < 5 ? "good night" : hour < 12 ? "good morning" : hour < 18 ? "good afternoon" : "good evening"
            }

            Item { width: 1; height: Theme.space4 }

            // The name, the password and the way out, on a plate of frosted glass
            Item {
                id: plateBox
                width: parent.width
                height: loginPlate.height
                Frost {
                    anchors.fill: parent
                    source: wallpaper.item ? wallpaper.item.source : ""
                    area: wallpaper
                    at: Qt.point(column.x + plateBox.x, column.y + plateBox.y)
                    radius: loginPlate.radius
                }
                Surface {
                    id: loginPlate
                    width: parent.width
                    height: loginColumn.implicitHeight + 2 * inset
                    inset: Theme.space2
                    Column {
                        id: loginColumn
                        x: loginPlate.inset
                        y: loginPlate.inset
                        width: parent.width - 2 * loginPlate.inset
                        spacing: Theme.space2
                        TextField {
                            id: user
                            width: parent.width
                            placeholderText: "Name"
                            enabled: !root.busy
                            // What is typed is no answer to whether to restart
                            onTextChanged: ways.no()
                            onAccepted: pass.field.forceActiveFocus()
                        }

                        TextField {
                            id: pass
                            width: parent.width
                            echoMode: TextInput.Password
                            placeholderText: root.busy ? "Logging in" : "Password"
                            enabled: !root.busy
                            error: root.error
                            onAccepted: root.login()
                        }

                        Binding { target: root; property: "fieldReady"; value: user.field.activeFocus || pass.field.activeFocus }

                        // The window gets the keyboard only once it is shown: the name first, or the
                        // password when the name is already there
                        Timer {
                            interval: 150
                            repeat: true
                            running: !root.busy && !user.field.activeFocus && !pass.field.activeFocus
                            onTriggered: (user.text === "" ? user : pass).field.forceActiveFocus()
                        }

                        PowerRow { width: parent.width; ask: ways; typed: pass.text !== ""; capsLock: caps.on }
                    }
                }
            }
        }

        Column {
            anchors { right: parent.right; bottom: parent.bottom; margins: Theme.space8 }
            Word { anchors.right: parent.right }
        }

        // Black over everything while nobody is there; it fades, so waking up is not a flash
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: idle.isIdle ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.durReveal; easing.type: Easing.InOutQuad } }
        }
    }
}
