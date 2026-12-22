// What GLaDOS answers on Aperture's slide (ApSheet), and what waits for a yes: on the card of the
// slides' "FACT:" notes, where her own note stands, as tall as what it says; the notes it stands
// on step back. Its first word names it, its text is set in the face that is read, and its
// keys are words; the one that says yes stands on a line.
import QtQuick

Item {
    id: answer

    required property var ap
    /// The most height it may take
    property real most: ApStyle.px(600)
    readonly property bool asks: ap.pending.length > 0
    readonly property bool shows: asks || ap.reply !== ""

    // What it said stays on it while it fades
    property string kept: ""
    property bool keptAsks: false
    readonly property string says: asks ? ap.pending.map(p => p.summary).join("; ") + "." : ap.reply
    onSaysChanged: keep()
    onShowsChanged: keep()
    Component.onCompleted: keep()
    function keep() { if (shows) { kept = says; keptAsks = asks } }

    height: box.implicitHeight
    visible: opacity > 0
    enabled: shows
    opacity: shows ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 160 } }

    ApFactCard {
        id: box
        width: parent.width
        height: parent.height
        Column {
            width: parent.width
            spacing: ApStyle.px(6)
            ApText {
                kind: "lead"
                size: 25
                color: ApStyle.cardInk
                text: answer.keptAsks ? "GLaDOS asks" : "GLaDOS"
            }
            Rectangle { width: parent.width; height: ApStyle.leader; antialiasing: true; color: ApStyle.rule }
            ApText {
                width: parent.width
                color: ApStyle.cardInk
                lineHeightMode: Text.FixedHeight
                lineHeight: ApStyle.px(26)
                wrapMode: Text.WordWrap
                // A long answer ends in an ellipsis on the last line the card has room for
                elide: Text.ElideRight
                maximumLineCount: Math.max(3, Math.floor((answer.most - ApStyle.px(140)) / ApStyle.px(26)))
                text: ApStyle.unwidowed(answer.kept)
            }
            Item { width: 1; height: ApStyle.px(6) }
            Row {
                anchors.right: parent.right
                spacing: ApStyle.px(24)
                ApButton { visible: answer.keptAsks; ink: ApStyle.cardInk; text: "Deny"; onClicked: answer.ap.decide(false) }
                ApButton { visible: answer.keptAsks; ink: ApStyle.cardInk; main: true; text: "Approve"; onClicked: answer.ap.decide(true) }
                ApButton { visible: !answer.keptAsks; ink: ApStyle.cardInk; text: "Thanks"; onClicked: answer.ap.reply = "" }
            }
        }
    }
}
