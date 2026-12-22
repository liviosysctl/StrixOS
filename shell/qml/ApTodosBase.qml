// The to-dos as the note about them (ApNoteTodos) and their own slide (ApSlideTodos) tell them:
// in which order, and what is said of when one is due.
import QtQuick
import "ApDue.js" as Due

ApNoteBase {
    /// When a to-do is due: { late, today, words, brief }. Late is one whose hour, or whose day where it
    /// has no hour, is over ("overdue since 09:00", "overdue since yesterday"); `words` is empty without a date,
    /// and `brief` is the same in the column of a list ("18:00", "tomorrow", "Friday"): the list
    /// shows by itself which hours of today are over
    function dueOf(t) {
        if (!t.due) return { late: false, today: false, words: "", brief: "" }
        const at = new Date(t.due), day = new Date(at.getFullYear(), at.getMonth(), at.getDate()).getTime()
        const whole = Due.wholeDay(t.due), days = Math.round((day - dayStart) / dayLong), late = Due.overdue(t.due, ap.now)
        const hour = whole ? "" : Qt.formatDateTime(at, "HH:mm")
        const named = Math.abs(days) < 7 ? Qt.formatDateTime(at, "dddd") : Qt.formatDateTime(at, Math.abs(days) < 300 ? "d MMMM" : "d MMMM yyyy")
        const words = days === 0 ? (late ? "overdue since " + hour : "due " + (hour || "today")) : days === -1 ? "overdue since yesterday" : days < 0 ? "overdue since " + named
            : "due " + (days === 1 ? "tomorrow" : named) + (hour && days < 7 ? " at " + hour : "")
        const near = days === 1 ? "tomorrow" : Math.abs(days) < 7 ? named : Qt.formatDateTime(at, "d MMM")
        const brief = days === 0 ? hour || "today" : days === -1 ? "since yesterday" : days < 0 ? "since " + near : near
        return { late: late, today: days === 0 && !late, words: words, brief: brief }
    }
    /// The open to-dos as they are shown: what is late first, then what is due today, by their
    /// time, and the others as they came
    readonly property var ranked: {
        const rank = t => { const d = dueOf(t); return d.late ? 0 : d.today ? 1 : 2 }
        return ap.todos.map((t, i) => ({ t: t, r: rank(t), at: t.due ? new Date(t.due).getTime() : 0, i: i }))
            .sort((a, b) => a.r - b.r || (a.r < 2 ? a.at - b.at : 0) || a.i - b.i).map(x => x.t)
    }
    /// How many are late and due today, as the sentence that follows their number
    readonly property string dueWords: {
        const all = ap.todos.map(t => dueOf(t)), late = all.filter(d => d.late).length, due = all.filter(d => d.today).length
        const are = n => n === 1 ? " is " : " are "
        if (all.length === 1) return late + due === 0 ? "" : late > 0 ? " It is overdue." : " It is due today."
        return late > 0 ? " " + words(late) + are(late) + "overdue" + (due > 0 ? ", " + lower(words(due)) + " due today." : ".")
            : due > 0 ? " " + words(due) + are(due) + "due today." : ""
    }
    /// A to-do in a line: what it is, and in slanted print when it is due, bold where that is over
    function told(t, title, always) {
        const d = dueOf(t), w = d.words.replace(/ /g, "&nbsp;")
        return plain(ApStyle.whole(title)) + (d.late ? "&nbsp; <b><i>" + w + "</i></b>" : d.today || (always && w !== "") ? "&nbsp; <font color=\"" + ApStyle.inkSoft + "\"><i>" + w + "</i></font>" : "")
    }
}
