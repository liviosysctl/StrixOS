// One setting: its name, how it stands (`value`) and its control at the right. A line under the name
// (`text`) only where it says what neither the name nor the control does. A row that leads somewhere
// (`link`) or has one obvious action (`pressable`) takes a press over its whole width.
// `row` is its address in shell/settings.toml: Search opens the page there and the row lights up.
//   SettingsRow { row: "trash"; title: "Trash"; value: "12 MB"; Button { text: "Empty" } }
import QtQuick
import QtQuick.Templates as T
import Strix

Item {
    id: root

    property string row: ""
    property string title
    property string text
    /// How it stands, before the control: a word or a figure
    property string value
    property string iconName
    /// Shown at the left instead of the symbol
    property Component mark: null
    /// The line under the name tells of something wrong
    property bool problem: false
    /// Leads to another page or window: an arrow at the right, and the keyboard reaches the row
    property bool link: false
    /// It opens more of the same page instead
    property bool unfolds: false
    property bool pressable: root.link
    /// The keyboard reaches the row itself: it has no control of its own that does the same
    property bool reachable: root.link
    property bool last: false
    /// What a control has grown by under the pointer (SettingsBin): the row neither turns over nor gets
    /// higher for that, or the control would run away from the pointer
    readonly property real spare: Array.from(slot.children).reduce((sum, c) => sum + (c.grown || 0), 0)
    readonly property bool grows: Array.from(slot.children).some(c => c.grown !== undefined)
    /// Its controls, at the right; under the words where the row is too narrow for both
    default property alias control: slot.data
    /// What belongs to it over the whole width, under it
    property alias below: under.data
    signal pressed()

    /// How far the light of a row under the pointer reaches past its words
    readonly property int over: Theme.space2
    readonly property real lead: root.iconName !== "" || root.mark ? Theme.icon + Theme.space3 : 0
    readonly property bool stacked: slot.width > 0 && root.width - root.lead - (slot.width - root.spare) - (reading.visible ? reading.width + Theme.space4 : 0) < 170

    /// A list hangs open under the control: the words stay beside its first line
    readonly property bool tall: !root.stacked && slot.height > 2 * Theme.control

    /// Where the middle of its words is: for what is drawn beside them
    readonly property real middle: words.y + words.height / 2

    /// The keyboard is on the row itself
    readonly property alias reached: press.visualFocus
    /// Gives it the keyboard
    function take() { press.forceActiveFocus(Qt.TabFocusReason) }

    /// Lights up for a moment: it is what was searched for
    function flash() { light.active = true; light.item.restart() }

    width: parent ? parent.width : implicitWidth
    implicitWidth: 480
    implicitHeight: main.height + (under.height > 0 ? under.height + Theme.space4 : 0)

    Loader {
        id: light
        active: false
        anchors { fill: parent; topMargin: Theme.space1; bottomMargin: Theme.space1; leftMargin: -root.over; rightMargin: -root.over }
        sourceComponent: Rectangle {
            id: glow
            function restart() { shine.restart() }
            radius: Theme.radiusMd
            color: Theme.alpha(Theme.accentText, 0.16)
            opacity: 0
            SequentialAnimation {
                id: shine
                NumberAnimation { target: glow; property: "opacity"; to: 1; duration: Theme.durBase }
                // look: duration because it says where to look, also where nothing moves
                PauseAnimation { duration: 1200 }
                NumberAnimation { target: glow; property: "opacity"; to: 0; duration: Theme.durReveal }
                ScriptAction { script: light.active = false }
            }
        }
    }

    T.AbstractButton {
        id: press
        width: parent.width
        height: main.height
        visible: root.pressable
        enabled: root.enabled
        focusPolicy: root.reachable ? Qt.StrongFocus : Qt.NoFocus
        hoverEnabled: true
        Accessible.name: root.title
        onClicked: root.pressed()
        Keys.onReturnPressed: root.pressed()
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Item {
            Rectangle {
                anchors { fill: parent; topMargin: Theme.space1; bottomMargin: Theme.space1; leftMargin: -root.over; rightMargin: -root.over }
                radius: Theme.radiusMd
                color: Theme.alpha(Theme.text, press.down ? 0.08 : press.hovered ? 0.05 : 0)
                Behavior on color { ColorAnimation { duration: Theme.durFast } }
                FocusRing { target: press; anchors.margins: 0; targetRadius: Theme.radiusSm }
            }
        }
    }

    Item {
        id: main
        width: parent.width
        // A multiple of 4: at a scale of 125 % or 150 % every row starts on a whole pixel
        height: Math.ceil((root.stacked
            ? words.height + Theme.space2 + slot.height + 2 * Theme.space3
            : Math.max(words.height, slot.height, Theme.control) + 2 * Theme.space3 - Theme.space1) / 4) * 4

        // A symbol carries its whole motion with it (StrixUI): made only where one shows
        Loader {
            active: root.iconName !== "" || root.mark !== null
            y: words.y + (words.height - height) / 2
            sourceComponent: root.mark || symbol
            Component { id: symbol; Icon { name: root.iconName; color: Theme.textMuted } }
        }
        Column {
            id: words
            x: root.lead
            y: root.stacked ? Theme.space3 : root.tall ? slot.y + Math.round((Theme.control - height) / 2) : Math.round((main.height - height) / 2)
            width: parent.width - x - arrow.room - (reading.visible ? reading.width + Theme.space4 : 0) - (root.stacked ? 0 : slot.width + (slot.width > 0 ? Theme.space4 : 0))
            Label { visible: root.title !== ""; width: parent.width; text: root.title; textStyle: "label"; elide: Text.ElideRight }
            Label {
                width: parent.width
                visible: root.text !== ""
                text: root.text
                textStyle: "caption"
                color: root.problem ? Theme.error : Theme.textMuted
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                property int lines: 1
                onLineCountChanged: if (root.spare === 0) lines = lineCount
                maximumLineCount: root.spare > 0 ? lines : 20
            }
        }
        Label {
            id: reading
            visible: root.value !== ""
            x: parent.width - width - arrow.room - (root.stacked || slot.width === 0 ? 0 : slot.width + Theme.space4)
            y: words.y + (words.height - height) / 2
            width: Math.min(implicitWidth, Math.round(root.width * 0.5))
            text: root.value
            color: root.problem ? Theme.error : Theme.textMuted
            elide: Text.ElideMiddle
        }
        Row {
            id: slot
            // One that grows stays at the right end: what stands after it must not slide from under the pointer
            x: root.stacked && !root.grows ? words.x : parent.width - width - arrow.room
            y: root.stacked ? words.y + words.height + Theme.space2 : Math.round((main.height - height) / 2)
            spacing: Theme.space2
        }
        Loader {
            id: arrow
            readonly property real room: root.link ? Theme.icon + Theme.space2 : 0
            active: root.link
            x: parent.width - width
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Icon { name: root.unfolds ? "chevron-down" : "chevron-right"; color: Theme.textFaint }
        }
    }

    Column {
        id: under
        x: root.lead
        y: main.height - Theme.space1
        width: parent.width - x
        spacing: Theme.space2
    }

    Rectangle {
        visible: !root.last
        anchors.bottom: parent.bottom
        width: parent.width
        height: Theme.lineHair
        color: Theme.rowLine
    }
}
