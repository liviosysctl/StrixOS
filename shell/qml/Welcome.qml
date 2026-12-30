// The welcome at the first login: a sheet over the dimmed desktop that walks through what wants
// setting up once, each step skippable and all of it in Settings later. The network (Settings ›
// Network as it is), the album of the desktop (the theme picker, and whether the plate stays),
// the phone (the QR code of the Strix app), Tailscale, and the keys worth knowing first. "Done" on the last step opens the
// cheat sheet with every key.
// Shown once: ~/.local/state/strix/welcomed (the same mark as before there was a welcome, so a
// machine that is set up already never sees it). Not on the ISO and not in tests (STRIX_WELCOME).
// Search "Welcome", Settings › About or `qs -c strix ipc call welcome open` bring it back.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix

Scope {
    id: root

    /// The theme picker of the shell
    property var picker
    property bool open: false
    property int step: 0
    /// Away for a moment while something else is in front
    property bool aside: false
    readonly property var steps: [
        { id: "hello", title: "Welcome" },
        { id: "network", title: "The network" },
        { id: "picture", title: "The picture" },
        { id: "phone", title: "The phone" },
        { id: "tailnet", title: "Tailscale" },
        { id: "assistant", title: "The assistant" },
        { id: "keys", title: "The keys" }
    ]
    readonly property string mark: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/welcomed"

    function show() {
        root.step = 0
        root.aside = false
        root.open = true
    }
    function finish(withKeys) {
        root.open = false
        if (PhoneLink.status.pairing) PhoneLink.stopPairing()
        // touch, not FileView.setText(""): an empty text left the mark unwritten, and the welcome
        // came back after every update
        const dir = root.mark.substring(0, root.mark.lastIndexOf("/"))
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && touch "$2"', "sh", dir, root.mark])
        if (withKeys) Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "cheatsheet", "toggle"])
    }
    function go(to) {
        if (to < 0 || to >= root.steps.length) return
        stepIn.direction = to > root.step ? 1 : -1
        root.step = to
        stepIn.restart()
        if (root.steps[to].id === "tailnet") readTailnet.running = true
    }

    IpcHandler {
        target: "welcome"
        function open(): void { root.show() }
        function isOpen(): bool { return root.open }
    }

    // The first login: a moment after the desktop is there, once
    FileView {
        id: seen
        path: root.mark
        printErrors: false
        onLoadFailed: if (Quickshell.env("STRIX_WELCOME") === "1") arrive.start()
    }
    Timer { id: arrive; interval: 3000; onTriggered: root.show() }

    // Whatever opens over the desktop meanwhile (the theme picker, a key that is tried out) puts
    // the welcome aside; it comes back once nothing stands in front any more
    Connections {
        target: Front
        function onTopChanged() { if (!Front.top && root.aside) back.restart() }
    }
    Timer { id: back; interval: 200; onTriggered: if (!Front.top) root.aside = false }

    property bool tailnet: false
    Process {
        id: readTailnet
        command: ["strix-tailnet", "state"]
        stdout: StdioCollector { onStreamFinished: root.tailnet = text.trim() === "on" }
    }
    Process { id: setTailnet; onExited: readTailnet.running = true }

    Presence { id: presence; open: root.open && !root.aside }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-welcome"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open && !root.aside ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        Surface {
            id: sheet
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) sheet.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            width: Math.min(parent.width - Theme.space8 * 2, 640)
            height: Math.min(parent.height - Theme.space8 * 2, 560)
            anchors.centerIn: parent

            // Where the steps stand: a dot each, the one of this step longer and in the light of the hour
            Row {
                id: dots
                x: Theme.space5
                y: Theme.space5
                spacing: Theme.space1
                Repeater {
                    model: root.steps.length
                    Rectangle {
                        required property int index
                        height: Theme.space1 + 2
                        width: index === root.step ? 4 * height : height
                        radius: height / 2
                        color: index === root.step ? Theme.accentText : index < root.step ? Theme.textMuted : Theme.border
                        Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } }
                        Behavior on color { ColorAnimation { duration: Theme.durBase } }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.go(parent.index) }
                        Accessible.role: Accessible.Button
                        Accessible.name: "Step " + (index + 1) + " of " + root.steps.length
                        Accessible.onPressAction: root.go(index)
                    }
                }
            }
            Flickable {
                id: scroll
                x: Theme.space5
                y: dots.y + dots.height + Theme.space4
                width: parent.width - 2 * Theme.space5
                height: buttons.y - y - Theme.space4
                contentHeight: pages.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Item {
                    id: pages
                    width: scroll.width
                    height: Math.max(scroll.height, current.implicitHeight)
                    readonly property Item current: [hello, network, picture, phone, tailnet, assistant, learn][root.step]
                    // A new step comes in from the side it lies on
                    transform: Translate { id: stepShift }
                    ParallelAnimation {
                        id: stepIn
                        property int direction: 1
                        NumberAnimation { target: stepShift; property: "x"; from: stepIn.direction * Theme.space5; to: 0; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        NumberAnimation { target: pages; property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    }

                    // ------------------------------------------------ hello
                    // The title page: the owl wakes up
                    Column {
                        id: hello
                        visible: root.step === 0
                        y: Math.max(0, (pages.height - height) / 2)
                        width: parent.width
                        spacing: Theme.space4
                        readonly property bool seen: hello.visible && presence.present
                        StrixMark {
                            id: first
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 360
                            ink: Theme.text
                            once: true
                            running: hello.seen
                        }
                        onSeenChanged: if (hello.seen) first.again()
                        Word { anchors.horizontalCenter: parent.horizontalCenter }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 380
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "Set up the network, the pictures of the desktop, your phone and Tailscale. Each step can "
                                + "wait, and everything is in Settings later."
                        }
                    }

                    // ------------------------------------------------ network
                    Column {
                        id: network
                        visible: root.step === 1
                        width: parent.width
                        spacing: Theme.space4
                        PageHead { width: parent.width; reading: networkPage.reading; caption: "Network" }
                        SettingsNetwork {
                            id: networkPage
                            active: root.open && network.visible
                            width: parent.width
                        }
                    }

                    // ------------------------------------------------ picture
                    Column {
                        id: picture
                        visible: root.step === 2
                        width: parent.width
                        spacing: Theme.space2
                        PageHead {
                            width: parent.width
                            reading: Theme.albums[Theme.album] ? Theme.albums[Theme.album].name : "Your desktop"
                            caption: "Album"
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "The desktop shows old pictures from an album and takes its colours from the one that hangs. "
                                + "Super G opens the picker any time."
                        }
                        SettingRow {
                            width: parent.width
                            last: true
                            title: Theme.aboutPlate ? Theme.aboutPlate.title : Theme.about.name
                            text: Theme.aboutPlate ? Theme.aboutPlate.short : ""
                            Row {
                                spacing: Theme.space4
                                PlateColours { anchors.verticalCenter: parent.verticalCenter; plate: Theme.aboutPlate }
                                // One filled button on a page: the one that leads on
                                Button {
                                    text: "Choose"
                                    enabled: !!root.picker
                                    onClicked: root.picker.show()
                                }
                            }
                        }
                        // Whether it stays: two ways to have it, both in sight
                        Row {
                            id: ways
                            readonly property bool keep: !!(root.picker && root.picker.state && root.picker.state.keep)
                            // A chosen tile rises out of its place
                            topPadding: Theme.space2
                            spacing: Theme.space3
                            component Way: ChoiceTile {
                                required property bool keeps
                                width: (pages.width - Theme.space3) / 2
                                autoExclusive: true
                                enabled: !!root.picker
                                checked: ways.keep === keeps
                                // What the service of the themes makes of it is what counts
                                onClicked: { checked = Qt.binding(() => ways.keep === keeps); if (ways.keep !== keeps) { Sounds.switched(keeps); root.picker.keep(keeps) } }
                            }
                            Way { keeps: false; iconName: "refresh-cw"; text: "The whole album"; note: "Another picture every ten minutes" }
                            Way { keeps: true; iconName: "image"; text: "This picture"; note: "It stays until you choose another" }
                        }
                    }

                    // ------------------------------------------------ phone
                    Column {
                        id: phone
                        visible: root.step === 3
                        width: parent.width
                        spacing: Theme.space2
                        readonly property var pairing: PhoneLink.status.pairing || null
                        PageHead { width: parent.width; reading: "Phone" }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "With the Strix app on Android the phone sends files and the clipboard, plays the "
                                + "media of this desktop, works as its touchpad and tells you what happens here."
                        }
                        SettingRow {
                            width: parent.width
                            last: true
                            title: phone.pairing ? "Scan this code with the Strix app" : PhoneLink.paired !== "" ? PhoneLink.paired + " is paired" : "Pair a phone"
                            text: phone.pairing ? "The code is valid for five minutes" : !PhoneLink.running ? "The link to the phone is not running" : ""
                            Button {
                                variant: phone.pairing ? "quiet" : "default"
                                iconName: phone.pairing ? "" : "smartphone"
                                text: phone.pairing ? "Cancel" : "Pair"
                                enabled: PhoneLink.running
                                onClicked: phone.pairing ? PhoneLink.stopPairing() : PhoneLink.startPairing()
                            }
                        }
                        PairCode {
                            visible: phone.pairing !== null
                            anchors.horizontalCenter: parent.horizontalCenter
                            edge: 240
                            rows: phone.pairing ? phone.pairing.rows : []
                        }
                    }

                    // ------------------------------------------------ tailnet
                    Column {
                        id: tailnet
                        visible: root.step === 4
                        width: parent.width
                        spacing: Theme.space2
                        PageHead { width: parent.width; reading: "Tailscale" }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "Your machines in one private network, wherever they are: the phone reaches this "
                                + "desktop from outside, and SSH takes the password only from there. Turning it on "
                                + "the first time opens the page where this machine joins your tailnet."
                        }
                        SettingRow {
                            width: parent.width
                            last: true
                            title: "Use Tailscale"
                            text: "The Wi-Fi panel of the bar has this switch too"
                            Switch {
                                look: "bar"
                                checked: root.tailnet
                                enabled: !setTailnet.running
                                onToggled: {
                                    Sounds.switched(checked)
                                    root.tailnet = checked
                                    setTailnet.command = ["strix-tailnet", checked ? "on" : "off"]
                                    setTailnet.running = true
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ the assistant
                    // He comes out of the gold dust and lifts his hat
                    Column {
                        id: assistant
                        visible: root.step === 5
                        width: parent.width
                        spacing: Theme.space2
                        readonly property bool seen: assistant.visible && presence.present
                        PageHead { width: parent.width; reading: Butler.name }
                        Loader {
                            width: parent.width
                            height: 180
                            active: assistant.seen
                            sourceComponent: ButlerFace {
                                arrives: true
                                Timer { running: true; interval: 3400; onTriggered: Butler.happens("greeting") }
                            }
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "He keeps you company: in the bar, and as a widget on the desktop. He brings what is new, watches "
                                + "over timers and updates, and does not disturb while you play."
                                + (Butler.chat ? " Super A opens the chat with him." : "")
                        }
                        SettingRow {
                            width: parent.width
                            last: true
                            title: Butler.name + " on the desktop"
                            text: "Settings › Assistant has more"
                            Switch {
                                look: "bar"
                                checked: Butler.on
                                onToggled: { Sounds.switched(checked); Butler.set("on", checked) }
                            }
                        }
                    }

                    // ------------------------------------------------ keys
                    Column {
                        id: learn
                        visible: root.step === 6
                        width: parent.width - seal.width - Theme.space6
                        spacing: Theme.space1
                        PageHead { id: keysHead; width: parent.width; reading: "Keys" }
                        Repeater {
                            model: [
                                { action: "Search: apps, settings, commands", keys: "Super Space" },
                                { action: "A terminal", keys: "Super Return" },
                                { action: "Every key", keys: "Super K" },
                                { action: "The theme picker", keys: "Super G" },
                                { action: "The clipboard history", keys: "Super V" },
                                { action: "Every workspace and its windows", keys: "Super O" },
                                { action: "The assistant", keys: "Super A" },
                                { action: "Lock the screen", keys: "Super Escape" }
                            ]
                            KeyLine {
                                required property var modelData
                                width: learn.width
                                action: modelData.action
                                keys: modelData.keys
                            }
                        }
                    }
                    // The last page is signed: the owl over the word
                    Column {
                        id: seal
                        visible: learn.visible
                        anchors { right: parent.right; verticalCenter: learn.verticalCenter; verticalCenterOffset: keysHead.height / 2 }
                        spacing: Theme.space4
                        Owl { width: 212 }
                        Word { anchors.horizontalCenter: parent.horizontalCenter }
                    }
                }
            }

            Item {
                id: buttons
                x: Theme.space5
                y: parent.height - height - Theme.space5
                width: parent.width - 2 * Theme.space5
                height: Theme.control
                Button {
                    variant: "quiet"
                    text: "Skip all"
                    visible: root.step < root.steps.length - 1
                    onClicked: root.finish(false)
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Theme.space2
                    Button { anchors.verticalCenter: parent.verticalCenter; variant: "quiet"; text: "Back"; visible: root.step > 0; onClicked: root.go(root.step - 1) }
                    Button {
                        id: next
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "primary"
                        // It leads on; the last one ends it
                        effect: root.step === root.steps.length - 1 ? "" : "arrow"
                        text: root.step === root.steps.length - 1 ? "Done" : "Next"
                        onClicked: root.step === root.steps.length - 1 ? root.finish(true) : root.go(root.step + 1)
                    }
                }
            }
        }

        // Escape goes back through the steps and skips the rest from the first one
        WayOut {
            name: "welcome"
            open: root.open && !root.aside
            windows: [overlay]
            first: next
            stays: true
            onAsked: root.show()
            onDismissed: root.finish(false)
            onDisplaced: root.aside = true
        }
        StepBack { when: root.open && !root.aside && root.step > 0; onTaken: root.go(root.step - 1) }
    }
}
