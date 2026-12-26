// A figure in the tall letters of the titles, large, with its unit small beside it on the same line. Its ciphers do not
// stand in columns, so a 1 leaves no hole, and its first one stands with its ink on the same edge as
// the words over it, whatever room the letter itself keeps at its left.
import QtQuick
import Strix

Item {
    id: root

    property string value
    property string unit
    property string textStyle: "emblem"
    property color color: Theme.text
    /// The size of the letters, where no style of the brand book has it (the hour over a whole widget)
    property real pixelSize: Theme.styles[textStyle].pixelSize
    /// The size of a leaf of a calendar: the one figure of a small widget that is about a day
    readonly property int leafSize: 92
    /// Where its letters stand
    readonly property real ground: big.y + big.baselineOffset
    /// The middle of the ciphers, from the top: they are 0.82 of their size high and stand low in their line
    readonly property real middle: ground - pixelSize * 0.41

    implicitWidth: big.x + big.implicitWidth + (unit !== "" ? Theme.space1 + small.implicitWidth : 0)
    implicitHeight: Math.round(pixelSize)

    Label {
        id: big
        x: -Math.round(ink.tightBoundingRect.x)
        text: root.value
        textStyle: root.textStyle
        color: root.color
        font.pixelSize: root.pixelSize
        font.features: ({ "liga": 0, "calt": 0, "lnum": 1, "pnum": 1 })
        lineHeight: root.pixelSize
    }
    TextMetrics { id: ink; font: big.font; text: root.value }
    Label {
        id: small
        x: big.x + big.implicitWidth + Theme.space1
        width: Math.min(implicitWidth, Math.max(0, root.width - x))
        elide: Text.ElideRight
        text: root.unit
        textStyle: "body"
        color: Theme.textMuted
        anchors.baseline: big.baseline
    }
}
