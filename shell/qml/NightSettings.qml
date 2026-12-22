// How warm the night light is and from when to when, in the panel of the dock and in Settings. The
// screen shows a warmth while it is dragged. The hours stand on a line from noon to noon, so the
// night is one piece in its middle; its two ends move by a quarter of an hour.
import QtQuick
import QtQuick.Templates as T
import Strix

Column {
    id: root

    property alias first: warmth
    /// The kelvin beside the line. Off where they stand large above it
    property bool told: true

    spacing: Theme.space2

    Slider {
        id: warmth
        width: parent.width
        iconName: "thermometer"
        // Warmer to the right, for the arrow keys too: they always go up
        from: -NightLight.coolest
        to: -NightLight.warmest
        stepSize: 100
        snapMode: T.Slider.SnapAlways
        valueText: root.told ? NightLight.warmth + " K" : ""
        Accessible.name: "Warmth of the night light"
        value: -NightLight.warmth
        onMoved: {
            NightLight.look(-value)
            if (!pressed) keep.restart()
        }
        onPressedChanged: {
            if (pressed) return
            NightLight.choose()
            // Dragging has broken the binding
            value = Qt.binding(() => -NightLight.warmth)
        }
        // With the arrow keys: kept once they rest
        Timer { id: keep; interval: 600; onTriggered: NightLight.choose() }
    }

    Item {
        width: parent.width
        height: Theme.control + Theme.space3
        visible: !NightLight.own

        Icon { id: symbol; name: "clock"; y: (Theme.control - height) / 2 }

        T.RangeSlider {
            id: hours

            /// Minutes since noon
            function minutes(hour) {
                const at = hour.split(":")
                return (Number(at[0]) * 60 + Number(at[1]) + 720) % 1440
            }
            function hour(minutes) {
                const at = (Math.round(minutes) + 720) % 1440
                return String(Math.floor(at / 60)).padStart(2, "0") + ":" + String(at % 60).padStart(2, "0")
            }
            /// An end was let go, or the arrow keys rest
            function save() {
                const from = hours.hour(first.value), to = hours.hour(second.value)
                if (from !== NightLight.from) NightLight.setFrom(from)
                if (to !== NightLight.to) NightLight.setTo(to)
            }
            function load() { setValues(hours.minutes(NightLight.from), hours.minutes(NightLight.to)) }

            x: symbol.width + Theme.space2
            width: warmth.width - x - warmth.rightPadding
            height: Theme.control
            from: 0
            to: 1440
            stepSize: 15
            snapMode: T.RangeSlider.SnapAlways
            hoverEnabled: true
            Accessible.name: "Hours of the night light"
            first.onMoved: rests.restart()
            second.onMoved: rests.restart()
            first.onPressedChanged: if (!first.pressed) hours.save()
            second.onPressedChanged: if (!second.pressed) hours.save()
            Component.onCompleted: load()

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            Timer { id: rests; interval: 600; onTriggered: if (!hours.first.pressed && !hours.second.pressed) hours.save() }
            Connections {
                target: NightLight
                enabled: !hours.first.pressed && !hours.second.pressed && !rests.running
                function onFromChanged() { hours.load() }
                function onToChanged() { hours.load() }
            }

            background: Item {
                Rectangle {
                    y: parent.height / 2
                    width: parent.width
                    height: Theme.lineHair
                    color: Theme.borderStrong
                    Rectangle {
                        x: hours.first.visualPosition * parent.width
                        width: (hours.second.visualPosition - hours.first.visualPosition) * parent.width
                        height: parent.height
                        color: Theme.accentText
                    }
                }
            }
            first.handle: End { end: hours.first }
            second.handle: End { end: hours.second }
        }

        // Its two hours, each under its end; they make room for each other
        Label {
            id: evening
            x: hours.x + Math.max(0, Math.min(hours.first.visualPosition * hours.width - width / 2, hours.width - width - morning.width - Theme.space2))
            y: Theme.control - Theme.space1
            textStyle: "caption"
            text: hours.hour(hours.first.value)
        }
        Label {
            id: morning
            x: Math.max(evening.x + evening.width + Theme.space2, hours.x + Math.min(hours.second.visualPosition * hours.width - width / 2, hours.width - width))
            y: evening.y
            textStyle: "caption"
            text: hours.hour(hours.second.value)
        }
    }

    /// One end of the night: the thumb of a Slider, with a ring for the keys
    component End: Rectangle {
        id: thumb
        required property var end
        /// The pointer has it: the ring is only for the keys
        property bool held: false
        onActiveFocusChanged: if (!activeFocus) held = false
        Connections {
            target: thumb.end
            function onPressedChanged() { if (thumb.end.pressed) thumb.held = true }
            function onMoved() { if (!thumb.end.pressed) thumb.held = false }
        }
        x: end.visualPosition * (hours.width - width)
        y: (hours.height - height) / 2
        width: Theme.space1
        height: Theme.space3
        radius: width / 2
        color: Theme.text
        scale: end.pressed ? 1.3 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } }
        Rectangle {
            anchors { fill: parent; margins: -Theme.space1 }
            radius: width / 2
            color: "transparent"
            border { width: Theme.lineHair; color: Theme.accentText }
            visible: thumb.activeFocus && !thumb.held
        }
    }
}
