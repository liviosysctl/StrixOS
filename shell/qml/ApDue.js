// When a to-do is due: one meaning of "overdue" for the notes of Aperture's sheet (ApTodosBase), for
// what GLaDOS says of them (ApModel), and for the rows (TodoRow) and the widget of the desktop.
.pragma library

/// A to-do for a day is due when that day ends: so nobody who only compares times, like the homelab,
/// calls it overdue before
function endOf(day) { return new Date(day.getFullYear(), day.getMonth(), day.getDate(), 23, 59) }

/// Whether a date stands for a whole day: it has no hour, or the hour is midnight or the end of the day
function wholeDay(due) {
    const at = new Date(due)
    return !/T/.test(due) || /T00:00(:00(\.0+)?)?Z?$/.test(due) || (at.getHours() === 0 && at.getMinutes() === 0) || (at.getHours() === 23 && at.getMinutes() === 59)
}

/// Whether what is due then is overdue at `now`: its hour is over, or its day where it has no hour
function overdue(due, now) {
    if (!due) return false
    const at = new Date(due), midnight = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
    return wholeDay(due) ? midnight(at) < midnight(now) : at.getTime() < now.getTime()
}
