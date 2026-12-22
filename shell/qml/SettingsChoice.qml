// One of several, as a list that opens under the value: for more than four options and for long
// names, where Segmented has no room. `model` holds the words, or { text, icon, detail }.
//   SettingsChoice { model: ["Never", "5 min"]; currentIndex: 1; onActivated: index => ... }
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T
import Strix

T.AbstractButton {
    id: root

    property var model: []
    property int currentIndex: -1
    /// Shown while none of them is chosen
    property string placeholder: "Choose"
    /// The widest it gets; a longer name is cut in the button and whole in the list
    property real most: 240
    signal activated(int index)

    function entry(i) {
        const m = root.model[i]
        return m === undefined ? { text: root.placeholder } : typeof m === "string" ? { text: m } : m
    }
    readonly property var now: root.entry(root.currentIndex)

    function show() {
        if (!list.item) list.active = true
        list.item.popup(root, root.width - list.item.width, root.height + Theme.space1)
    }

    HoverHandler { cursorShape: Qt.PointingHandCursor }
    implicitHeight: Theme.control
    implicitWidth: Math.min(root.most, words.implicitWidth + (mark.visible ? mark.width + Theme.space2 : 0) + arrow.width + 2 * Theme.space3 + Theme.space2)
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : Theme.dimDisabled
    Accessible.role: Accessible.ComboBox
    Accessible.name: root.now.text
    onClicked: root.show()
    Keys.onReturnPressed: root.show()
    // As in every list that opens: the arrows change the value without opening it
    Keys.onLeftPressed: if (root.currentIndex > 0) root.activated(root.currentIndex - 1)
    Keys.onRightPressed: if (root.currentIndex < root.model.length - 1) root.activated(root.currentIndex + 1)

    contentItem: Item {
        Icon {
            id: mark
            visible: !!root.now.icon
            name: root.now.icon || ""
            x: Theme.space3
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            id: words
            x: Theme.space3 + (mark.visible ? mark.width + Theme.space2 : 0)
            width: arrow.x - Theme.space2 - x
            anchors.verticalCenter: parent.verticalCenter
            text: root.now.text
            elide: Text.ElideRight
        }
        Icon {
            id: arrow
            name: "chevron-down"
            x: parent.width - width - Theme.space3
            anchors.verticalCenter: parent.verticalCenter
            color: root.hovered ? Theme.text : Theme.textMuted
        }
    }

    background: Rectangle {
        radius: Theme.radiusMd
        color: root.down ? Theme.surfaceSunken : root.hovered ? Theme.surfaceRaised : "transparent"
        border.width: Theme.lineHair
        border.color: root.hovered ? Theme.textMuted : Theme.borderStrong
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.durFast } }
        FocusRing { target: root }
    }

    // Made when it first opens: a page has many of them and most stay closed
    Loader {
        id: list
        active: false
        sourceComponent: Menu {
            id: menu
            readonly property real widest: {
                let w = root.width
                for (let i = 0; i < root.model.length; i++) {
                    const e = root.entry(i)
                    w = Math.max(w, metrics.advanceWidth(e.text) + (e.detail ? small.advanceWidth(e.detail) + Theme.space4 : 0) + Theme.icon + 6 * Theme.space2)
                }
                return Math.min(360, Math.ceil(w))
            }
            onOpened: currentIndex = root.currentIndex
            // Over a page and not over the desktop: nothing blurs what lies under it, so it is no glass
            background: Item {
                Rectangle { anchors.fill: parent; radius: Theme.radiusMd; color: Theme.background }
                Surface { anchors.fill: parent; elevation: "pop" }
            }
            width: widest
            height: Math.min(implicitHeight, 320)
            contentItem: ListView {
                implicitHeight: contentHeight
                model: menu.contentModel
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                currentIndex: menu.currentIndex
            }
            Repeater {
                model: root.model.length
                MenuItem {
                    id: option
                    required property int index
                    readonly property var e: root.entry(index)
                    readonly property bool chosen: index === root.currentIndex
                    text: e.text
                    shortcut: e.detail || ""
                    // The chosen one carries the check, the others leave room for it
                    iconName: chosen ? "check" : ""
                    leftPadding: chosen ? Theme.space2 : 2 * Theme.space2 + Theme.icon
                    onTriggered: if (!chosen) root.activated(index)
                }
            }
            FontMetrics { id: metrics; font.family: Theme.sans; font.pixelSize: Theme.styles.body.pixelSize }
            FontMetrics { id: small; font.family: Theme.sans; font.pixelSize: Theme.styles.caption.pixelSize }
        }
    }
}
