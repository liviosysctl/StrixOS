// A note of the slide as the investment slides write theirs: its first words heavy and slanted,
// and the text running on after them in the plain face, on the same line. What is wrong
// follows in orange.
//   ApNote { lead: "Seven to-dos"; said: "stand between you and the way out."; alarm: "One is overdue." }
import QtQuick

Text {
    id: note

    /// The first words, and what follows them
    property string lead: ""
    property string said: ""
    /// What is wrong, after that
    property string alarm: ""
    /// The colour of the first words
    property color tone: ApStyle.ink
    property real leadSize: 36
    property real size: 19

    function plain(s) { return ApStyle.whole(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function hex(c) {
        const two = v => Math.round(v * 255).toString(16).padStart(2, "0")
        return "#" + two(c.r) + two(c.g) + two(c.b)
    }

    textFormat: Text.RichText
    wrapMode: Text.WordWrap
    color: ApStyle.ink
    font.family: ApStyle.sans
    font.pixelSize: Math.round(ApStyle.px(size))
    font.variableAxes: ({ "wdth": ApStyle.plain })
    lineHeight: 1.1
    renderType: Text.NativeRendering
    text: "<span style=\"font-size:" + Math.round(ApStyle.px(leadSize)) + "px; font-weight:700; font-style:italic; color:" + hex(tone) + "\">"
        + plain(lead) + "</span>" + (said !== "" ? "&nbsp;&nbsp;" + plain(said) : "")
        + (alarm !== "" ? (said !== "" ? " " : "&nbsp;&nbsp;") + "<span style=\"font-weight:700; color:" + hex(ApStyle.orangeText) + "\">" + plain(alarm) + "</span>" : "")
}
