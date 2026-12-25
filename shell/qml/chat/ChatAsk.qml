// One of the staff wants to do something that needs a yes: what, what it means, and the answer.
// It is the only plate in a talk besides Livio's own words, so it is not read over. Answered, only
// a line stays.
import QtQuick
import Strix

Item {
    id: root

    /// { title, text, verb }
    required property var asks
    /// "", "yes" or "no"
    property string decided: ""
    signal answered(bool yes)
    implicitHeight: root.decided === "" ? plate.height : after.height

    Rectangle {
        id: plate
        visible: root.decided === ""
        width: Math.min(root.width, 520)
        height: all.implicitHeight + 2 * Theme.space4
        radius: Theme.radiusLg
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
        Column {
            id: all
            x: Theme.space4
            y: Theme.space4
            width: parent.width - 2 * x
            spacing: Theme.space1
            Label { width: parent.width; wrapMode: Text.WordWrap; textStyle: "heading"; text: root.asks.title }
            Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: root.asks.text || "" }
            Item { width: 1; height: Theme.space2 }
            Row {
                spacing: Theme.space2
                Button { variant: "primary"; text: root.asks.verb || "Do it"; onClicked: root.answered(true) }
                Button { variant: "quiet"; text: "Not now"; onClicked: root.answered(false) }
            }
        }
    }
    Row {
        id: after
        visible: root.decided !== ""
        height: 22
        spacing: Theme.space2
        Icon { anchors.verticalCenter: parent.verticalCenter; name: root.decided === "yes" ? "check" : "x" }
        Label { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, root.width - 80); elide: Text.ElideRight; color: Theme.textMuted; text: root.asks.title }
        Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "label"; text: root.decided === "yes" ? "Allowed" : "Declined" }
    }
}
