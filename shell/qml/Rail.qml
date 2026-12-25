// The bar down the left side, in a theme whose layout puts it there (Look): single pieces that
// stand on the wall one by one, each a small clear plate of the design system of Desktop 0
// (Aperture: Piece, PieceKey). What belongs together shares a piece. From the top: the mark of
// Desktop 0 with Search, the desktops as dots; in the middle the time; at the foot the state of
// the machine, the messages and the way out. Its buttons open the same quick panels as the top
// bar's, beside the rail instead of under it (Bar). The pieces come in from the left after the
// top bar has lifted away, one after the other.
//
// The tray, the keyboard layout and the microphone's mark have no place on it yet.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix
import Aperture

PanelWindow {
    id: rail

    required property var modelData
    /// The top bar (Bar): it knows the state of the machine and which panel is open
    required property var hub

    screen: modelData
    visible: hub.shown && Look.aside > 0

    WlrLayershell.namespace: "strix-rail"
    // A panel that hangs from the rail takes typing, as one from the bar does (Bar.qml)
    WlrLayershell.keyboardFocus: Popups.open && Popups.screen === rail.screenName ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true }
    implicitWidth: Look.rail
    exclusiveZone: Math.round(Look.left)
    color: "transparent"

    readonly property string screenName: modelData.name
    /// The quick panel open on this screen, as the top bar names it
    readonly property string dropHere: Popups.screen === screenName ? hub.drop : ""
    /// Where a panel stands beside the rail: the top of the button it belongs to
    function spot(name) {
        const item = ({ calendar: time, update: update, wifi: wifi, bluetooth: bluetooth, phone: phone, sound: sound, power: power, session: session })[name] || session
        return item.mapToItem(null, 0, 0).y
    }

    // Between the pieces is the desktop, as on the bar: a click there folds back what is open
    MouseArea { anchors.fill: parent; onPressed: Popups.close() }

    Component.onCompleted: hub.railCame(screenName, rail)
    Component.onDestruction: hub.railLeft(screenName)

    SystemClock { id: clock; precision: SystemClock.Minutes }

    /// How far a key takes the pointer beyond its sides: from the edge of the screen to the far
    /// side of the rail, so a throw of the pointer to the edge lands on it
    readonly property real reach: (width - Ap.control) / 2 + 1

    // One piece of the rail, in the colours of the theme shown. Later ones come in later, from
    // the top down and from the foot up.
    component Part: Piece {
        id: part
        property int turn: 0
        readonly property real shown: Look.turn(Look.railIn, turn)
        x: (rail.width - width) / 2
        glass: Theme.surfaceRaised
        edge: Theme.surfaceRaised
        opacity: shown
        transform: Translate { x: -40 * (1 - part.shown) }
    }

    // One button of a piece: a symbol, under it a figure if there is one
    component Key: PieceKey {
        id: key
        property string iconName
        property string figure
        /// What it is called, beside it when the pointer rests on it
        property string name
        /// What it stands for is on, and there is nothing to report
        property bool on: false
        property bool faint: false

        pressable: true
        reach: rail.reach
        lit: Theme.surfaceRaised
        openFill: Theme.accentSoft
        rule: Theme.border
        Hint { of: key; text: key.name; side: Edges.Right }

        Column {
            spacing: 1
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: key.iconName
                color: key.on ? Theme.accentText : key.faint ? Theme.textFaint : key.hovered || key.open ? Theme.text : Theme.textMuted
                hovered: key.hovered
            }
            Label {
                visible: key.figure !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                textStyle: "micro"
                color: Theme.textMuted
                text: key.figure
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => Popups.key(event)

        Column {
            y: Theme.space2
            width: parent.width
            spacing: Theme.space2

            // Aperture and Search
            Part {
                turn: 0
                PieceKey {
                    pressable: true
                    reach: rail.reach
                    lit: Theme.surfaceRaised
                    rule: Theme.border
                    onClicked: Desks.goZero()
                    Mark { tone: Desks.atZero ? "accent" : ""; size: 16 }
                }
                Key {
                    iconName: "search"
                    name: "Search"
                    onClicked: { Popups.close(); Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "search", "toggle"]) }
                }
            }
            // The desktops from the first one on, as dots: the one in front is a pill, the wheel goes through them
            Part {
                turn: 1
                PieceKey {
                    id: desks
                    reach: rail.reach
                    rule: Theme.border
                    readonly property int count: Math.max(5, ...Hyprland.workspaces.values.map(w => Desks.number(w.id)))
                    readonly property int current: Desks.number(Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : Desks.workspace(1))
                    onWheeled: delta => {
                        const to = current + (delta > 0 ? -1 : 1)
                        if (to >= 1 && to <= count) Desks.go(to)
                    }
                    Column {
                        Repeater {
                            model: desks.count
                            Item {
                                id: desk
                                required property int index
                                readonly property int number: index + 1
                                readonly property bool here: desks.current === number
                                readonly property bool used: Hyprland.workspaces.values.some(w => Desks.number(w.id) === desk.number && w.toplevels.values.length > 0)
                                width: 26
                                height: dot.height + 7
                                Rectangle {
                                    id: dot
                                    anchors.centerIn: parent
                                    width: 5
                                    height: desk.here ? 18 : 5
                                    radius: 2.5
                                    color: desk.here ? Theme.accent : desk.used || hover.hovered ? Theme.borderStrong : Theme.border
                                    Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
                                    Behavior on color { ColorAnimation { duration: Theme.durBase } }
                                }
                                // A dot is small: the pointer has it across the whole rail
                                Item {
                                    x: -rail.reach - 1
                                    width: parent.width + 2 * (rail.reach + 1)
                                    height: parent.height
                                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: Desks.go(desk.number) }
                                    Accessible.role: Accessible.Button
                                    Accessible.name: "Workspace " + desk.number
                                    Accessible.onPressAction: Desks.go(desk.number)
                                }
                            }
                        }
                    }
                }
            }
        }

        // The time, the hour over the minute; a click shows the month beside it
        Part {
            turn: 2
            anchors.verticalCenter: parent.verticalCenter
            PieceKey {
                id: time
                pressable: true
                reach: rail.reach
                lit: Theme.surfaceRaised
                openFill: Theme.accentSoft
                open: Popups.shows("calendar", rail.screenName)
                onClicked: Popups.toggle("calendar", rail.screenName)
                Label {
                    text: Qt.formatDateTime(clock.date, "HH") + "\n" + Qt.formatDateTime(clock.date, "mm")
                    textStyle: "code"
                    color: Theme.text
                    horizontalAlignment: Text.AlignHCenter
                    lineHeight: 14
                    lineHeightMode: Text.FixedHeight
                    font.weight: Font.Medium
                }
            }
        }

        Column {
            anchors { bottom: parent.bottom; bottomMargin: Theme.space2 }
            width: parent.width
            spacing: Theme.space2

            Part {
                turn: 3
                visible: hub.recording || hub.updateReady
                // While a recording runs: a click stops it
                Key {
                    visible: hub.recording
                    iconName: "video"
                    name: "Stop the recording"
                    on: true
                    figure: Math.floor(hub.recordingSeconds / 60) + ":" + ("0" + hub.recordingSeconds % 60).slice(-2)
                    onClicked: { Popups.close(); Quickshell.execDetached(["strix-capture", "stop"]) }
                }
                Key {
                    id: update
                    visible: hub.updateReady
                    iconName: "download"
                    name: "A newer version is ready"
                    on: true
                    open: rail.dropHere === "update"
                    onClicked: Popups.toggle("update", rail.screenName)
                }
            }
            // The state of the machine
            Part {
                turn: 2
                Key {
                    id: wifi
                    iconName: hub.networkIcon
                    name: "Network"
                    faint: hub.network === "Offline"
                    open: rail.dropHere === "wifi"
                    onClicked: Popups.toggle("wifi", rail.screenName)
                }
                Key {
                    id: bluetooth
                    visible: hub.adapter !== null
                    iconName: "bluetooth"
                    name: "Bluetooth"
                    figure: hub.btConnected > 0 ? String(hub.btConnected) : ""
                    faint: !(hub.adapter && hub.adapter.enabled)
                    open: rail.dropHere === "bluetooth"
                    onClicked: Popups.toggle("bluetooth", rail.screenName)
                }
                Key {
                    id: phone
                    visible: PhoneLink.devices.length > 0
                    iconName: "smartphone"
                    name: "Phone"
                    figure: PhoneLink.phone && PhoneLink.phone.battery !== null && PhoneLink.phone.battery !== undefined
                        ? String(PhoneLink.phone.battery) : ""
                    faint: PhoneLink.phone === null
                    open: rail.dropHere === "phone"
                    onClicked: Popups.toggle("phone", rail.screenName)
                }
                Key {
                    id: sound
                    iconName: hub.volumeIcon
                    name: "Sound"
                    faint: hub.muted
                    open: rail.dropHere === "sound"
                    onClicked: Popups.toggle("sound", rail.screenName)
                    // Scrolling turns the volume in steps of 5 %
                    onWheeled: delta => {
                        if (!hub.sink || !hub.sink.audio) return
                        hub.sink.audio.muted = false
                        hub.sink.audio.volume = Math.max(0, Math.min(1, hub.sink.audio.volume + (delta > 0 ? 0.05 : -0.05)))
                    }
                }
                Key {
                    id: power
                    visible: hub.hasBattery
                    iconName: hub.charging ? "battery-charging" : "battery-medium"
                    name: "Power"
                    figure: String(Math.round(hub.charge * 100))
                    open: rail.dropHere === "power"
                    onClicked: Popups.toggle("power", rail.screenName)
                }
            }
            // The messages and the way out stand closer together
            Column {
                width: parent.width
                spacing: Theme.space1
                Part {
                    turn: 1
                    Key {
                        iconName: "bell"
                        name: "Notifications"
                        figure: Notifs.count > 0 ? String(Notifs.count) : ""
                        open: Popups.shows("notifications", rail.screenName)
                        onClicked: Popups.toggle("notifications", rail.screenName)
                    }
                }
                Part {
                    turn: 0
                    Key {
                        id: session
                        iconName: "power"
                        name: "Log out or shut down"
                        open: rail.dropHere === "session"
                        onClicked: Popups.toggle("session", rail.screenName)
                    }
                }
            }
        }
    }
}
