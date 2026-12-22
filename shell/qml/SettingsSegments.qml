// Two to four short options side by side for a value that also changes from elsewhere: after a press
// it follows `currentIndex` again, once what it stands for had time to change. It looks like
// StrixUI's Segmented, but is one stop of the keyboard with one ring, where that has one for each
// option and leaves the ring behind when an arrow chooses.
// model: ["Dark", "Light"] or [{ text: "Light", icon: "sun", enabled: false }]
import QtQuick
import QtQuick.Templates as T
import Strix

T.Control {
    id: root

    property var model: []
    property int currentIndex: 0
    signal activated(int index)

    /// What shows as chosen: the pressed one until `currentIndex` had time to follow
    property int shown: root.currentIndex

    function entry(i) { const m = root.model[i]; return typeof m === "string" ? { text: m } : m || ({}) }
    function choose(i) {
        root.shown = i
        settle.restart()
        root.activated(i)
    }
    /// The next one that can be chosen on that side, -1 without one
    function beside(way) {
        for (let i = root.shown + way; i >= 0 && i < root.model.length; i += way) if (root.entry(i).enabled !== false) return i
        return -1
    }

    implicitWidth: row.implicitWidth + 2 * padding
    implicitHeight: Theme.control
    // The thumb stands one step inside the track
    padding: Theme.space1
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.PageTabList
    // At the first option the left arrow is free: it leads back to the list of the pages
    Keys.onLeftPressed: event => { const i = root.beside(-1); if (i >= 0) root.choose(i); else event.accepted = false }
    Keys.onRightPressed: { const i = root.beside(1); if (i >= 0) root.choose(i) }

    Timer {
        id: settle
        interval: 2000
        onTriggered: root.shown = Qt.binding(() => root.currentIndex)
    }

    background: Rectangle {
        radius: Theme.radiusMd
        color: Theme.surfaceSunken
        border.width: Theme.lineHair
        border.color: Theme.borderStrong
        FocusRing { target: root; targetRadius: Theme.radiusMd }
        Rectangle {
            readonly property Item at: options.count > root.shown ? options.itemAt(root.shown) : null
            x: root.padding + (at ? at.x : 0)
            y: root.padding
            width: at ? at.width : 0
            height: parent.height - 2 * root.padding
            radius: Theme.radiusMd - root.padding
            color: Theme.accent
            opacity: root.enabled ? 1 : Theme.dimDisabled
            Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
            Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
        }
    }

    contentItem: Row {
        id: row
        Repeater {
            id: options
            model: root.model.length
            T.AbstractButton {
                id: option
                required property int index
                readonly property var what: root.entry(index)
                readonly property bool selected: index === root.shown

                height: row.height
                leftPadding: Theme.space3
                rightPadding: Theme.space3
                implicitWidth: leftPadding + rightPadding + words.implicitWidth
                enabled: what.enabled !== false
                opacity: enabled ? 1 : Theme.dimDisabled
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                Accessible.role: Accessible.PageTab
                Accessible.name: what.text || ""
                Accessible.selected: selected
                onClicked: root.choose(index)
                HoverHandler { cursorShape: Qt.PointingHandCursor }

                contentItem: Row {
                    id: words
                    spacing: Theme.space2
                    Icon {
                        visible: !!option.what.icon
                        name: option.what.icon || ""
                        hovered: option.hovered
                        tinted: !option.selected
                        color: label.color
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        id: label
                        text: option.what.text || ""
                        textStyle: "caption"
                        font.weight: Font.Medium
                        color: option.selected ? Theme.inkOnAccent : option.hovered ? Theme.text : Theme.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                        Behavior on color { ColorAnimation { duration: Theme.durBase } }
                    }
                }
            }
        }
    }
}
