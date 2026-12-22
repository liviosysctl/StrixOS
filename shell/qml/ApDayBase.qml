// The day as the note about it (ApNoteToday) and its own slide (ApSlideToday) tell it: the
// appointments with an hour as { title, from, to, start, end } (from and to in hours of today),
// those of the whole day, and the sentence that says what runs and what comes.
import QtQuick

ApNoteBase {
    id: day

    // By way of their text: the calendar is asked every minute, and nothing is laid out or
    // built anew while it says the same
    readonly property string timedText: JSON.stringify(ap.today.filter(e => !e.all_day && e.starts_at).map(e => {
        const start = new Date(e.starts_at).getTime(), end = e.ends_at ? new Date(e.ends_at).getTime() : start + 1800000
        const hours = t => Math.max(0, Math.min(24, (t - dayStart) / 3600000))
        return { title: e.title, from: hours(start), to: hours(end), start: start, end: end }
    }).sort((a, b) => a.start - b.start))
    readonly property var timed: JSON.parse(timedText)
    readonly property var whole: ap.today.filter(e => e.all_day).map(e => e.title)
    readonly property real nowAt: ap.now.getHours() + ap.now.getMinutes() / 60
    /// The hours its rail shows: from eight to ten, wider where something lies outside
    readonly property int from: Math.max(0, Math.floor(Math.min(8, nowAt - 0.5, ...timed.map(e => e.from))))
    readonly property int to: Math.min(24, Math.ceil(Math.max(22, nowAt + 0.5, ...timed.map(e => e.to))))

    readonly property var running: timed.filter(e => e.from <= nowAt && e.to > nowAt)
    readonly property var coming: timed.filter(e => e.from > nowAt)
    readonly property string leadWords: !signedIn ? "No calendar" : running.length > 0 ? running[0].title : coming.length > 0 ? coming[0].title
        : ap.today.length > 0 ? "Nothing more" : "Nothing"

    function hour(ms) { return Qt.formatDateTime(new Date(ms), "HH:mm") }
    function at(e) { return e.title + " at " + hour(e.start) }
    /// What follows the first words, where the first `named` of what runs and comes have their
    /// names on the rail: two of what comes are told anyway; of those after them that are not
    /// on the rail the names, or only how many, where that is too long (`counted`)
    function saidWith(named, counted) {
        if (!signedIn) return "while signed out."
        const next = running.length > 0 ? coming : coming.slice(1), told = next.slice(0, 2)
        const left = next.slice(Math.max(2, named - (running.length || 1)))
        let s
        if (running.length > 0)
            s = "until " + hour(running[0].end) + (running.length > 1 ? ", and " + listed(running.slice(1).map(e => e.title + " until " + hour(e.end))) : "") + "."
                + (told.length > 0 ? " Then " + listed(told.map(at)) + "." : "")
        else if (coming.length > 0) s = "at " + hour(coming[0].start) + (told.length > 0 ? ", then " + listed(told.map(at)) : "") + "."
        else s = "is scheduled today."
        if (left.length > 0) s += counted ? " " + words(left.length) + (left.length === 1 ? " more comes" : " more come") + " after." : " Later " + listed(left.map(at)) + "."
        if (whole.length > 0) s += " All day: " + listed(whole) + "."
        return s
    }
}
