// One of the staff wants to do something that needs a yes: what, what it means, and the answer.
// A line over it and the one filled button of the talk keep it from being read over. Answered, only a
// line of words stays.
import QtQuick
import Strix

Item {
    id: root

    /// { title, text, verb }
    required property var asks
    /// "", "yes" or "no"
    property string decided: ""
    signal answered(bool yes)
    readonly property bool open: root.decided === ""
    implicitHeight: root.open ? all.implicitHeight : after.height

    Column {
        id: all
        visible: root.open
        width: parent.width
        topPadding: Theme.space1
        spacing: Theme.space1
        Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.borderStrong }
        Item { width: 1; height: Theme.space2 }
        Label { width: parent.width; wrapMode: Text.WordWrap; textStyle: "heading"; text: root.asks.title }
        Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: root.asks.text || "" }
        Item { width: 1; height: Theme.space2 }
        Row {
            spacing: Theme.space2
            Button { variant: "primary"; text: root.asks.verb || "Do it"; onClicked: root.answered(true) }
            Button { variant: "quiet"; text: "Not now"; onClicked: root.answered(false) }
        }
    }
    Row {
        id: after
        visible: !root.open
        height: 22
        spacing: Theme.space2
        Icon { anchors.verticalCenter: parent.verticalCenter; name: root.decided === "yes" ? "check" : "x" }
        Label { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, root.width - 80); elide: Text.ElideRight; color: Theme.textMuted; text: root.asks.title }
        Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "label"; text: root.decided === "yes" ? "Allowed" : "Declined" }
    }
}
