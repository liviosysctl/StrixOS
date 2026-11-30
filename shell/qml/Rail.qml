// The bar as a rail down the left side, in a theme whose layout puts it there (Look): what the
// top bar has, stood on end on one plate with cut corners. From the top: the mark of Desktop 0,
// Search, the desktops; in the middle the time; at the foot the state of the machine, the
// messages and the way out. Its buttons open the same quick panels as the top bar's, beside the
// rail instead of under it (Bar). It comes in from the left after the top bar has lifted away,
// its parts one after the other.
//
// Provisional, like the layout: the tray, the keyboard layout and the microphone's mark have no
// place on it yet.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Strix

PanelWindow {
    id: rail

    required property var modelData
    /// The top bar (Bar): it knows the state of the machine and which panel is open
    required property var hub

    screen: modelData
    visible: hub.shown && Look.aside > 0

    WlrLayershell.namespace: "strix-rail"
    anchors { top: true; bottom: true; left: true }
    implicitWidth: Look.rail
    exclusiveZone: Math.round(Look.left)
    color: "transparent"

    readonly property string screenName: modelData.name
    /// The quick panel open on this screen, as the top bar names it
    readonly property string dropHere: Popups.screen === screenName ? hub.drop : ""
    /// Where a panel stands beside the rail: the top of the button it belongs to
    function spot(name) {
        const item = ({ calendar: time, update: update, wifi: wifi, bluetooth: bluetooth, sound: sound, power: power, session: session })[name] || session
        return item.mapToItem(null, 0, 0).y
    }

    Component.onCompleted: hub.railCame(screenName, rail)
    Component.onDestruction: hub.railLeft(screenName)

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // One button of the rail: a symbol, under it a figure if there is one. Open, it carries the
    // stroke of the rail at its left.
    component Key: Item {
        id: key
        property string iconName
        property string figure
        property bool open: false
        property bool on: false
        property bool faint: false
        /// Its place from the top or the foot: later ones come in later
        property int turn: 0
        signal clicked()

        readonly property real shown: Look.turn(Look.railIn, turn)
        width: parent ? parent.width : 0
        height: 36 + (label.visible ? label.height : 0)
        opacity: shown
        transform: Translate { x: -Theme.space5 * (1 - key.shown) }

        Rectangle {
            anchors.fill: parent
            color: hover.hovered || key.open ? Theme.accentSoft : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
        }
        Rectangle {
            width: 3
            height: key.open ? parent.height : 0
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.focus
            Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } }
        }
        Icon {
            y: 10
            anchors.horizontalCenter: parent.horizontalCenter
            name: key.iconName
            color: key.on ? Theme.accentText : key.faint ? Theme.textFaint : hover.hovered || key.open ? Theme.text : Theme.textMuted
            hovered: hover.hovered
        }
        Text {
            id: label
            visible: key.figure !== ""
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
            text: key.figure
            color: Theme.textMuted
            font { family: Theme.mono; pixelSize: 10 }
        }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: press; onTapped: key.clicked() }
        scale: press.pressed ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => Popups.key(event)

        // The plate: one margin from the edge of the screen, in from the left
        Cut {
            id: plate
            x: Theme.space2 - Look.rail * (1 - Look.railIn)
            y: Theme.space2
            width: Look.rail - Theme.space2
            height: parent.height - 2 * Theme.space2
            corner: 12
            fill: Theme.surface
            line: Theme.border
            opacity: Look.railIn

            // The stroke of the theme runs down the plate as it arrives
            Rectangle {
                x: parent.width - 2
                y: plate.corner
                width: 2
                height: (parent.height - 3 * plate.corner) * Look.railIn
                color: Theme.focus
                opacity: 0.6
            }

            Column {
                id: head
                y: plate.corner
                width: parent.width
                spacing: Theme.space1

                // Desktop 0: a ring around a core, a point circling it while it is in front
                Item {
                    id: zero
                    width: parent.width
                    height: 40
                    readonly property real shown: Look.turn(Look.railIn, 0)
                    opacity: shown
                    scale: 0.6 + 0.4 * shown
                    Rectangle {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        color: "transparent"
                        border { width: 2; color: Desks.onZero ? Theme.accent : Theme.textMuted }
                        Rectangle { anchors.centerIn: parent; width: Desks.onZero ? 8 : 3; height: width; radius: width / 2; color: Desks.onZero ? Theme.accent : Theme.textMuted
                            Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } } }
                        Item {
                            anchors.fill: parent
                            visible: Desks.onZero
                            RotationAnimator on rotation { running: Desks.onZero && rail.visible && !Theme.reducedMotion; from: 0; to: 360; duration: 4 * Theme.durLoop; loops: Animation.Infinite }
                            Rectangle { x: parent.width / 2 - 2.5; y: -4; width: 5; height: 5; radius: 2.5; color: Theme.focus }
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: Desks.goZero() }
                }
                Key {
                    turn: 1
                    iconName: "search"
                    onClicked: { Popups.close(); Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "search", "toggle"]) }
                }
                Item { width: 1; height: Theme.space2 }

                // The desktops from the first one on, as short bars: the wheel goes through them
                Column {
                    id: desks
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6
                    readonly property int count: Math.max(5, ...Hyprland.workspaces.values.map(w => Desks.number(w.id)))
                    readonly property int current: Desks.number(Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : Desks.workspace(1))
                    Repeater {
                        model: desks.count
                        Item {
                            id: desk
                            required property int index
                            readonly property int number: index + 1
                            readonly property bool here: desks.current === number
                            readonly property bool used: Hyprland.workspaces.values.some(w => Desks.number(w.id) === desk.number && w.toplevels.values.length > 0)
                            readonly property real shown: Look.turn(Look.railIn, 2 + index * 0.5)
                            width: 24
                            height: 8
                            opacity: shown
                            Rectangle {
                                anchors.centerIn: parent
                                width: desk.here ? 22 : hover.hovered ? 16 : 10
                                height: 4
                                color: desk.here ? Theme.accent : desk.used ? Theme.textMuted : Theme.border
                                Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } }
                                Behavior on color { ColorAnimation { duration: Theme.durFast } }
                            }
                            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: Desks.go(desk.number) }
                        }
                    }
                }
            }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse
                onWheel: event => {
                    const to = desks.current + (event.angleDelta.y > 0 ? -1 : 1)
                    if (event.angleDelta.y === 0) return
                    if (to === 0) Desks.goZero()
                    else if (to >= 1 && to <= desks.count) Desks.go(to)
                }
            }

            // The time, the hour over the minute; a click shows the month beside it
            Item {
                id: time
                anchors.centerIn: parent
                width: parent.width
                height: digits.height + Theme.space3
                readonly property bool open: Popups.shows("calendar", rail.screenName)
                readonly property real shown: Look.turn(Look.railIn, 4)
                opacity: shown
                scale: 0.8 + 0.2 * shown
                Rectangle { anchors.fill: parent; color: timeHover.hovered || time.open ? Theme.accentSoft : "transparent" }
                Column {
                    id: digits
                    anchors.centerIn: parent
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDateTime(clock.date, "HH"); color: Theme.text; font { family: Theme.mono; pixelSize: 20; weight: Font.DemiBold } }
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 14; height: 2; color: Theme.focus }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDateTime(clock.date, "mm"); color: Theme.textMuted; font { family: Theme.mono; pixelSize: 20 } }
                }
                HoverHandler { id: timeHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Popups.toggle("calendar", rail.screenName) }
            }

            Column {
                id: foot
                anchors { bottom: parent.bottom; bottomMargin: plate.corner }
                width: parent.width
                spacing: Theme.space1

                // While a recording runs: a click stops it
                Key {
                    turn: 7
                    visible: hub.recording
                    iconName: "video"
                    on: true
                    figure: Math.floor(hub.recordingSeconds / 60) + ":" + ("0" + hub.recordingSeconds % 60).slice(-2)
                    onClicked: { Popups.close(); Quickshell.execDetached(["strix-capture", "stop"]) }
                }
                Key {
                    id: update
                    turn: 6
                    visible: hub.updateReady
                    iconName: "download"
                    on: true
                    open: rail.dropHere === "update"
                    onClicked: Popups.toggle("update", rail.screenName)
                }
                Key {
                    id: wifi
                    turn: 5
                    iconName: "wifi"
                    faint: hub.network === "Offline"
                    open: rail.dropHere === "wifi"
                    onClicked: Popups.toggle("wifi", rail.screenName)
                }
                Key {
                    id: bluetooth
                    turn: 4
                    visible: hub.adapter !== null
                    iconName: "bluetooth"
                    figure: hub.btConnected > 0 ? String(hub.btConnected) : ""
                    faint: !(hub.adapter && hub.adapter.enabled)
                    open: rail.dropHere === "bluetooth"
                    onClicked: Popups.toggle("bluetooth", rail.screenName)
                }
                Key {
                    id: sound
                    turn: 3
                    iconName: hub.muted ? "volume-x" : "volume-2"
                    figure: hub.muted ? "" : String(Math.round(hub.volume * 100))
                    faint: hub.muted
                    open: rail.dropHere === "sound"
                    onClicked: Popups.toggle("sound", rail.screenName)
                    // Scrolling turns the volume in steps of 5 %
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            if (!hub.sink || !hub.sink.audio) return
                            const step = event.angleDelta.y > 0 ? 0.05 : event.angleDelta.y < 0 ? -0.05 : 0
                            hub.sink.audio.muted = false
                            hub.sink.audio.volume = Math.max(0, Math.min(1, hub.sink.audio.volume + step))
                        }
                    }
                }
                Key {
                    id: power
                    turn: 2
                    visible: hub.hasBattery
                    iconName: hub.charging ? "battery-charging" : "battery-medium"
                    figure: String(Math.round(hub.charge * 100))
                    open: rail.dropHere === "power"
                    onClicked: Popups.toggle("power", rail.screenName)
                }
                Key {
                    turn: 1
                    iconName: "bell"
                    figure: Notifs.count > 0 ? String(Notifs.count) : ""
                    open: Popups.shows("notifications", rail.screenName)
                    onClicked: Popups.toggle("notifications", rail.screenName)
                }
                Key {
                    id: session
                    turn: 0
                    iconName: "power"
                    open: rail.dropHere === "session"
                    onClicked: Popups.toggle("session", rail.screenName)
                }
            }
        }
    }
}
