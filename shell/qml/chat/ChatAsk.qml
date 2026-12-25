// One of the staff wants to do something that needs a yes: what, what it means, and the answer.
// It is the only plate in a talk besides Livio's own words, so it is not read over.
import QtQuick
import Strix

Rectangle {
    id: root
    /// { title, text, verb }
    required property var asks
    implicitHeight: all.implicitHeight + 2 * Theme.space4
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
        Label { width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: root.asks.text }
        Item { width: 1; height: Theme.space2 }
        Row {
            spacing: Theme.space2
            Button { variant: "primary"; text: root.asks.verb }
            Button { variant: "quiet"; text: root.asks.no || "Not now" }
        }
    }
}
