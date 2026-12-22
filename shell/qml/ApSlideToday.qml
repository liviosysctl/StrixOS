// The day as a slide of its own (ApContent): the rail of today, large, with every appointment
// named over its block and when it is (ApDayRail), what runs and what comes as the sentence
// over it, and the days that follow as a list, beside the rail or, on a narrow screen, under it.
import QtQuick

ApDayBase {
    id: slide

    readonly property bool wide: width > ApStyle.px(1500)
    readonly property real railWide: wide ? width - ApStyle.px(500) : width
    property var plan: null

    implicitHeight: fits

    // As on the slide, tried out: here every appointment is named, also what is over, and the
    // picture gives way before a name does
    readonly property var asks: [width, height, railRoom, timedText, nowAt, ApStyle.u, ApStyle.univers]
    readonly property real railRoom: (wide ? height : height * 0.66) - rail.y
    onAsksChanged: soon.restart()
    Timer { id: soon; interval: 0; onTriggered: slide.arrange() }
    Component.onCompleted: arrange()
    function arrange() {
        if (width <= 0 || railRoom <= 0) return
        let got = null
        for (let names = timed.length; names >= 0 && !got; names--) got = rail.fit(names, railWide, railRoom, 0.5)
        plan = got
    }
    /// The days after today: { day, date, items }
    readonly property var days: {
        const out = []
        for (let i = 1; i < 7; i++) {
            const from = new Date(ap.now.getFullYear(), ap.now.getMonth(), ap.now.getDate() + i), to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + 1)
            const items = ap.week.filter(e => { const at = new Date(e.starts_at || e.due); return at >= from && at < to }).map(e => ({
                code: e.all_day ? "all day" : e.starts_at ? clock(e.starts_at) : "due",
                title: e.title, end: e.ends_at && !e.all_day ? "until " + clock(e.ends_at) : "" }))
            out.push({ day: i === 1 ? "Tomorrow" : Qt.formatDateTime(from, "dddd"), date: Qt.formatDateTime(from, "d MMMM"), items: items })
        }
        return out
    }

    /// None of them holds anything
    readonly property bool free: days.every(d => d.items.length === 0)

    ApText { id: time; y: -ApStyle.px(12); kind: "numeral"; size: 76; elide: Text.ElideNone; text: Qt.formatDateTime(slide.ap.now, "HH:mm") }
    Column {
        id: date
        x: time.width + ApStyle.px(20)
        anchors.bottom: time.baseline
        anchors.bottomMargin: -ApStyle.px(2)
        ApText { id: name; kind: "lead"; size: 32; text: Qt.formatDateTime(slide.ap.now, "dddd") }
        ApText { kind: "legal"; size: 20; color: ApStyle.inkSoft; text: Qt.formatDateTime(slide.ap.now, "d MMMM yyyy") }
    }
    ApHead {
        id: head
        note: slide
        x: date.x + date.width + ApStyle.px(70)
        // On one line with the name of the day
        y: date.y + name.baselineOffset - baselineOffset
        width: Math.min(slide.railWide - x, ApStyle.px(640))
        leadSize: 34
        size: 22
        lead: slide.leadWords
        said: slide.saidWith(100, false)
    }
    ApDayRail {
        id: rail
        day: slide
        shown: slide.timed
        plan: slide.plan
        timed: true
        size: 20
        longest: 300
        // The sentence stands beside the clock; the names begin under both
        y: Math.max(time.height, head.height) + ApStyle.px(24)
        width: slide.railWide
        readonly property real spare: Math.max(0, slide.railRoom - height)
        transform: Translate { y: rail.spare * 0.45 }
    }
    // The days that follow
    ApScroll {
        id: scroll
        x: slide.wide ? slide.width - width : 0
        y: slide.wide ? 0 : slide.height * 0.66 + ApStyle.px(20)
        width: slide.wide ? ApStyle.px(420) : slide.width
        height: slide.height - y
        contentHeight: week.height
        ApNote {
            visible: slide.signedIn && slide.free
            width: parent.width
            leadSize: 24
            size: 20
            lead: "Nothing"
            said: "is planned until " + slide.days[slide.days.length - 1].day + "."
        }
        Flow {
            id: week
            width: parent.width
            spacing: ApStyle.px(slide.wide ? 20 : 30)
            Repeater {
                model: slide.signedIn && !slide.free ? slide.days : []
                Column {
                    id: one
                    required property var modelData
                    readonly property bool idle: modelData.items.length === 0
                    width: slide.wide ? week.width : (week.width - 2 * week.spacing) / 3
                    opacity: idle ? 0.55 : 1
                    Item {
                        width: parent.width
                        height: ApStyle.px(one.idle ? 30 : 36)
                        ApText { id: title; kind: "lead"; size: 24; text: one.modelData.day }
                        ApText { x: title.width + ApStyle.px(10); anchors.baseline: title.baseline; kind: "legal"; size: 16; color: ApStyle.inkSoft; text: one.modelData.date + (one.idle ? ", nothing" : "") }
                    }
                    Repeater {
                        model: one.modelData.items
                        ApRow {
                            required property var modelData
                            size: 19
                            codeWidth: ApStyle.px(50)
                            code: modelData.code
                            text: modelData.title
                            end: modelData.end
                        }
                    }
                }
            }
        }
    }
}
