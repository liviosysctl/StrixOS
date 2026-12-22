// The day on Aperture's slide (ApContent): the time in the tall figures of a chamber number with
// the date beside it, under the rule what runs and what comes, one to a line with its hour in a
// column before it, and at the foot the day as a rail (ApDayRail), where the blocks are and
// someone stands at now. The names stand in the lines and only there.
import QtQuick

ApDayBase {
    id: today

    /// What is told, in lines: { at, title, until, now }
    readonly property var told: {
        if (!signedIn) return [{ at: "", title: "No calendar while signed out.", until: "", now: false }]
        const out = whole.map(t => ({ at: "All day", title: t, until: "", now: false }))
            .concat(running.map(e => ({ at: hour(e.start), title: e.title, until: "until " + hour(e.end), now: true })),
                coming.map(e => ({ at: hour(e.start), title: e.title, until: "", now: false })))
        if (running.length + coming.length === 0) out.push({ at: "", title: timed.length > 0 ? "Nothing more today." : whole.length > 0 ? "Nothing else today." : "Nothing is scheduled today.", until: "", now: false })
        return out
    }
    readonly property real pitch: ApStyle.px(31)
    readonly property real room: height - lines.y
    /// The rail keeps what it needs as long as that leaves what runs and what comes next. It is
    /// tried out, not bound: trying sets what it hangs on
    property var plan: null
    readonly property var asks: [rail.width, room, told.length, nowAt, timedText, ApStyle.u]
    onAsksChanged: soon.restart()
    Timer { id: soon; interval: 0; onTriggered: today.arrange() }
    Component.onCompleted: arrange()
    function arrange() { plan = rail.width > 0 ? rail.fit(0, rail.width, room - Math.min(told.length, 2) * pitch - ApStyle.px(10), 0.57) : null }
    readonly property int most: Math.max(1, Math.floor((room - (plan ? rail.height + ApStyle.px(10) : 0)) / pitch))
    readonly property int shown: told.length <= most ? told.length : Math.max(1, most - 1)

    ApText { id: time; y: -ApStyle.px(17); kind: "numeral"; size: 66; elide: Text.ElideNone; text: Qt.formatDateTime(today.ap.now, "HH:mm") }
    Column {
        x: time.width + ApStyle.px(16)
        width: today.width - x
        anchors.bottom: time.baseline
        anchors.bottomMargin: -ApStyle.px(2)
        ApText { kind: "lead"; text: Qt.formatDateTime(today.ap.now, "dddd") }
        // (the longest of these that fits)
        ApText { width: parent.width; color: ApStyle.inkSoft; text: ["d MMMM yyyy", "d MMMM", "d MMM"].map(f => Qt.formatDateTime(today.ap.now, f)).join("\u009C") }
    }
    ApRule { id: rule; y: time.y + time.baselineOffset + ApStyle.px(11); width: parent.width; opens: over.hovered }
    Column {
        id: lines
        y: rule.y + ApStyle.px(11)
        width: parent.width
        Repeater {
            model: today.told.slice(0, today.shown)
            Item {
                id: one
                required property var modelData
                width: lines.width
                height: today.pitch
                ApText {
                    id: at
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== ""
                    width: ApStyle.px(66)
                    color: one.modelData.now ? ApStyle.ink : ApStyle.inkSoft
                    font.weight: one.modelData.now ? Font.Bold : Font.Normal
                    text: one.modelData.at
                }
                ApText {
                    anchors { left: at.visible ? at.right : parent.left; right: until.left; rightMargin: ApStyle.px(12); baseline: until.baseline }
                    font.weight: one.modelData.now ? Font.Bold : Font.Normal
                    font.italic: one.modelData.now
                    text: one.modelData.title
                }
                ApText {
                    id: until
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    color: ApStyle.inkSoft
                    elide: Text.ElideNone
                    text: one.modelData.until
                }
            }
        }
        ApText {
            readonly property int more: today.told.length - today.shown
            visible: more > 0
            x: ApStyle.px(66)
            height: today.pitch
            verticalAlignment: Text.AlignVCenter
            color: ApStyle.inkSoft
            text: today.words(more) + (more === 1 ? " more comes after." : " more come after.")
        }
    }
    ApDayRail {
        id: rail
        day: today
        turn: 1
        y: today.height - height
        width: Math.min(today.width, ApStyle.px(700))
        plan: today.plan
    }
    // The clock and the date open the day as a slide of its own, as the first words of a note do
    Item {
        width: parent.width
        height: rule.y
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: today.expand() }
    }
}
