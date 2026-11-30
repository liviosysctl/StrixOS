// Desktop 0, the desktop of the assistant, as the wallpaper shows it (Background): a wall of pale
// panels with a few widgets on it. The widgets are mock-ups, nothing stands behind them yet: this
// is the place, the assistant moves in later. The look is provisional too, until the design
// system ApertureUI is built for the shell; its colours are those of themes/aperture/theme.toml,
// written here once more so the desktop already has them while it glides in, before the session
// has changed the theme. Forms of our own, nothing taken from the game.
//
// When the desktop comes to the front, everything on it arrives in turn: a line of light crosses
// the wall, the panels set themselves from the side of the first desktop, the ring starts to
// turn, the cards rise one after the other and fill.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Strix

Item {
    id: root

    /// This screen shows Desktop 0
    property bool active: false

    readonly property color seam: "#c2c8ce"
    readonly property color panel: "#e7eaed"
    readonly property color plate: "#f5f6f8"
    readonly property color ink: "#1a1d21"
    readonly property color quiet: "#555b63"
    readonly property color faint: "#7a818a"
    readonly property color blue: "#0b6fc0"
    readonly property color orange: "#e06a00"

    /// A length of time, or none with reduced motion
    function ms(n) { return Theme.reducedMotion ? 1 : n }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // The wall: seams, and on them the panels
    Rectangle { anchors.fill: parent; color: root.seam }
    Grid {
        id: wall
        readonly property int side: 168
        columns: Math.ceil(root.width / side)
        readonly property int lines: Math.ceil(root.height / side)
        Repeater {
            model: wall.columns * wall.lines
            Item {
                id: tile
                required property int index
                readonly property int column: index % wall.columns
                readonly property int line: Math.floor(index / wall.columns)
                /// 0 not set yet, 1 in the wall
                property real set: 0
                width: wall.side
                height: wall.side
                Rectangle {
                    anchors { fill: parent; margins: 1 }
                    // No two panels the same: a shade from the place in the wall
                    color: Qt.darker(root.panel, 1 + ((tile.column * 7 + tile.line * 13) % 5) * 0.006)
                    opacity: tile.set
                    scale: 0.86 + 0.14 * tile.set
                }
                SequentialAnimation {
                    id: setting
                    ScriptAction { script: tile.set = 0 }
                    // From the side of the first desktop, line by line a little later
                    PauseAnimation { duration: root.ms((wall.columns - 1 - tile.column) * 26 + tile.line * 14) }
                    NumberAnimation { target: tile; property: "set"; to: 1; duration: root.ms(Theme.durSlow); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring }
                }
                Connections {
                    target: root
                    function onActiveChanged() { if (root.active) setting.restart() }
                }
                Component.onCompleted: if (root.active) setting.restart()
            }
        }
    }

    // The ring behind the figure, turning slowly, and the figure of the desktop
    Item {
        id: figure
        // Clear of the rail, which stands at the left on this desktop
        x: Theme.space8 + Look.rail
        y: root.height - height - Theme.space8
        width: Math.min(root.height * 0.5, 460)
        height: width
        opacity: root.arrived
        scale: 0.9 + 0.1 * root.arrived

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            RotationAnimator on rotation { running: root.active && !Theme.reducedMotion; from: 0; to: 360; duration: 90000; loops: Animation.Infinite }
            ShapePath {
                strokeColor: root.seam
                strokeWidth: 2
                fillColor: "transparent"
                strokeStyle: ShapePath.DashLine
                dashPattern: [1, 6]
                PathAngleArc { centerX: figure.width / 2; centerY: figure.height / 2; radiusX: figure.width / 2 - 2; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: root.blue
                strokeWidth: 3
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: figure.width / 2; centerY: figure.height / 2; radiusX: figure.width / 2 - 14; radiusY: radiusX; startAngle: 100; sweepAngle: 150 * root.arrived }
            }
            ShapePath {
                strokeColor: root.orange
                strokeWidth: 3
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: figure.width / 2; centerY: figure.height / 2; radiusX: figure.width / 2 - 14; radiusY: radiusX; startAngle: 280; sweepAngle: 150 * root.arrived }
            }
        }
        Text {
            anchors.centerIn: parent
            text: "0"
            color: root.plate
            style: Text.Outline
            styleColor: root.seam
            font { family: Theme.mono; pixelSize: figure.height * 0.62; weight: Font.Light }
        }
    }

    // The time, as the sign of the desktop
    Column {
        x: figure.x + figure.width + Theme.space7
        y: figure.y + figure.height - height
        spacing: Theme.space1
        opacity: root.arrived
        transform: Translate { y: Theme.space5 * (1 - root.arrived) }
        Text {
            text: "DESKTOP 0"
            color: root.orange
            font { family: Theme.mono; pixelSize: 12; weight: Font.DemiBold; letterSpacing: 3 }
        }
        Text {
            text: Qt.formatDateTime(clock.date, "HH:mm")
            color: root.ink
            font { family: Theme.mono; pixelSize: 72; weight: Font.Light }
        }
        Text {
            text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            color: root.quiet
            font { family: Theme.sans; pixelSize: 15 }
        }
    }

    /// What arrives once, with the wall: the figure, its two arcs and the sign (0 to 1)
    property real arrived: 0
    NumberAnimation {
        id: arrival
        target: root
        property: "arrived"
        from: 0
        to: 1
        duration: root.ms(Theme.durReveal)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
    }

    // A card of the wall. It rises in its turn and then fills (filled goes from 0 to 1).
    component Card: Cut {
        id: card
        property string title
        property int turn: 0
        property real shown: 0
        property real filled: 0
        default property alias content: body.data

        width: 320
        height: head.height + body.height + 3 * Theme.space4
        corner: 14
        fill: root.plate
        line: root.seam
        opacity: shown
        scale: 0.94 + 0.06 * shown
        transform: Translate { y: Theme.space6 * (1 - card.shown) }

        // The stroke of the card grows down its side
        Rectangle {
            x: 0
            y: card.corner
            width: 3
            height: (parent.height - card.corner) * card.shown
            color: card.turn % 2 ? root.blue : root.orange
        }
        Text {
            id: head
            x: Theme.space4
            y: Theme.space4
            text: card.title.toUpperCase()
            color: root.quiet
            font { family: Theme.mono; pixelSize: 11; weight: Font.DemiBold; letterSpacing: 2 }
        }
        Column {
            id: body
            x: Theme.space4
            y: head.y + head.height + Theme.space3
            width: parent.width - 2 * Theme.space4
            spacing: Theme.space2
        }

        SequentialAnimation {
            id: rising
            ScriptAction { script: { card.shown = 0; card.filled = 0 } }
            PauseAnimation { duration: root.ms(260 + card.turn * 110) }
            NumberAnimation { target: card; property: "shown"; to: 1; duration: root.ms(Theme.durSlow); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring }
            NumberAnimation { target: card; property: "filled"; to: 1; duration: root.ms(Theme.durReveal); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
        Connections {
            target: root
            function onActiveChanged() { if (root.active) rising.restart() }
        }
        Component.onCompleted: if (root.active) rising.restart()
    }

    component Line: Text {
        color: root.ink
        font { family: Theme.sans; pixelSize: 14 }
        elide: Text.ElideRight
    }

    // One to-do: a box that fills when the card does, if it is done
    component Todo: Row {
        id: todo
        property string text
        property bool done: false
        property real filled: 0
        spacing: Theme.space2
        Rectangle {
            width: 16
            height: 16
            radius: Theme.radiusSm
            anchors.verticalCenter: parent.verticalCenter
            color: todo.done ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, todo.filled) : "transparent"
            border { width: 1; color: todo.done ? root.blue : root.faint }
        }
        Line {
            text: todo.text
            color: todo.done ? root.faint : root.ink
            font.strikeout: todo.done && todo.filled > 0.6
        }
    }

    // One measure: a name, a value and a bar that fills
    component Measure: Column {
        id: measure
        property string name
        property string value
        property real part: 0
        property real filled: 0
        property color ink: root.blue
        width: parent.width
        spacing: Theme.space1
        Item {
            width: parent.width
            height: label.height
            Line { id: label; text: measure.name }
            Line { anchors.right: parent.right; text: measure.value; color: root.quiet; font.family: Theme.mono }
        }
        Rectangle {
            width: parent.width
            height: 4
            radius: 2
            color: root.panel
            Rectangle { width: parent.width * measure.part * measure.filled; height: parent.height; radius: 2; color: measure.ink }
        }
    }

    Grid {
        id: cards
        anchors { right: parent.right; rightMargin: Theme.space8; top: parent.top; topMargin: Theme.space8 + Theme.control }
        columns: root.width >= 1500 ? 2 : 1
        spacing: Theme.space4
        horizontalItemAlignment: Grid.AlignRight

        Card {
            id: todos
            title: "To-dos"
            turn: 0
            Todo { text: "Water the plants"; done: true; filled: todos.filled }
            Todo { text: "Answer the letter"; filled: todos.filled }
            Todo { text: "Renew the library card"; filled: todos.filled }
            Todo { text: "Tidy the desk"; filled: todos.filled }
        }
        Card {
            title: "Today"
            turn: 1
            Repeater {
                model: [["09:00", "Morning round"], ["13:30", "Lunch"], ["17:00", "Training"]]
                Row {
                    required property var modelData
                    spacing: Theme.space3
                    Line { text: modelData[0]; color: root.orange; font.family: Theme.mono }
                    Line { text: modelData[1] }
                }
            }
        }
        Card {
            id: facility
            title: "Facility"
            turn: 2
            Measure { name: "Storage"; value: "62 %"; part: 0.62; filled: facility.filled }
            Measure { name: "Backup"; value: "02:00"; part: 1; filled: facility.filled; ink: root.orange }
            Measure { name: "Updates"; value: "3 waiting"; part: 0.3; filled: facility.filled }
        }
        Card {
            id: assistant
            title: "Assistant"
            turn: 3
            Line {
                width: parent.width
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
                color: root.quiet
                // Written out as the card fills
                readonly property string all: "Nothing is connected yet. This desktop is kept for the assistant."
                text: all.slice(0, Math.round(all.length * assistant.filled))
            }
            Rectangle {
                width: 8
                height: 2
                color: root.orange
                SequentialAnimation on opacity {
                    running: root.active && !Theme.reducedMotion
                    loops: Animation.Infinite
                    NumberAnimation { to: 0; duration: 500 }
                    NumberAnimation { to: 1; duration: 500 }
                }
            }
        }
    }

    Text {
        anchors { right: parent.right; rightMargin: Theme.space8; bottom: parent.bottom; bottomMargin: Theme.space7 }
        text: "Preview: mock-up widgets, nothing behind them yet"
        color: root.faint
        opacity: root.arrived
        font { family: Theme.sans; pixelSize: 12 }
    }

    // The line of light that crosses the wall first, from the side of the first desktop
    Item {
        id: light
        property real at: 1
        x: (root.width + width) * at - width
        width: 160
        height: root.height
        opacity: at > 0 && at < 1 ? 1 : 0
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.rgba(root.orange.r, root.orange.g, root.orange.b, 0.55) }
                GradientStop { position: 0.04; color: Qt.rgba(root.orange.r, root.orange.g, root.orange.b, 0.18) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        NumberAnimation { id: crossing; target: light; property: "at"; from: 1; to: 0; duration: root.ms(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
    }

    onActiveChanged: {
        if (!root.active) return
        arrival.restart()
        if (!Theme.reducedMotion) crossing.restart()
    }
}
