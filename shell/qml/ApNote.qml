// A note of the slide as the investment slides write theirs: its first words in the bold
// condensed face, slanted and a size larger, and the text running on after them in the face that
// is read, upright, on the same line. What is wrong follows, bold and slanted in the ink (orange
// is kept for the machine that is down). Its lines are never longer than a reader takes in
// (`measure`), and the last never holds one word alone.
//   ApNote { lead: "7 to-dos"; said: "stand between you and the way out."; alarm: "One is overdue." }
import QtQuick

Text {
    id: note

    /// The first words, and what follows them
    property string lead: ""
    property string said: ""
    /// What is wrong, after that
    property string alarm: ""
    /// The colour of the first words, and of what is wrong
    property color tone: ApStyle.ink
    property color alarmTone: ApStyle.ink
    /// What follows stands on a line of its own, not after the first words
    property bool apart: false
    readonly property string next: apart ? "<br>" : "&nbsp; "
    property real leadSize: 27
    property real size: 20
    /// The longest line, in units: about 45 letters of the face that is read
    readonly property real measure: ApStyle.px(size * 20)

    function plain(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function hex(c) {
        const two = v => Math.round(v * 255).toString(16).padStart(2, "0")
        return "#" + two(c.r) + two(c.g) + two(c.b)
    }
    /// The words after the first ones, the last two of them held together
    readonly property string after: {
        const all = [said, alarm].filter(s => s !== "")
        return all.length === 0 ? "" : ApStyle.unwidowed(all.join("\u0001"))
    }

    textFormat: Text.RichText
    wrapMode: Text.WordWrap
    color: ApStyle.inkSoft
    font.family: ApStyle.sans
    font.pixelSize: Math.max(1, ApStyle.px(size))
    font.variableAxes: ApStyle.univers ? ({}) : ({ "wdth": ApStyle.plain })
    // About one and a quarter of the size, as the slides set their notes (the faces of the
    // game keep about one and a half)
    lineHeight: ApStyle.univers ? 0.86 : 1.1
    renderType: Text.NativeRendering
    /// The first words stay on one line, unless they alone are longer than one
    readonly property string leading: {
        const s = plain(ApStyle.whole(lead)), wide = lead.length * Math.max(1, ApStyle.px(leadSize)) * 0.45
        return wide > width - ApStyle.px(8) ? s.replace(/ (?=\S+$)/, "&nbsp;") : s.replace(/ /g, "&nbsp;")
    }
    text: {
        const parts = after.split("\u0001")
        const said = note.said !== "" ? parts[0] : ""
        const alarm = note.alarm !== "" ? parts[parts.length - 1] : ""
        return "<span style=\"font-size:" + Math.round(Math.max(1, ApStyle.px(leadSize))) + "px; font-weight:700; font-style:italic; color:" + hex(tone) + "\">"
            + leading + "</span>" + (said !== "" ? next + plain(said) : "")
            + (alarm !== "" ? (said !== "" ? " " : next) + "<span style=\"font-weight:700; font-style:italic; color:" + hex(alarmTone) + "\">" + plain(alarm) + "</span>" : "")
    }
}
