// When a to-do of Aperture's sheet is due: one meaning of "overdue" for the notes (ApTodosBase)
// and for what GLaDOS says of them (ApModel).
.pragma library

/// Whether a date stands for a whole day: it has no hour, or the hour is midnight
function wholeDay(due) {
    const at = new Date(due)
    return !/T/.test(due) || /T00:00(:00(\.0+)?)?Z?$/.test(due) || (at.getHours() === 0 && at.getMinutes() === 0)
}

/// Whether what is due then is overdue at `now`: its hour is over, or its day where it has no hour
function overdue(due, now) {
    if (!due) return false
    const at = new Date(due), midnight = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
    return wholeDay(due) ? midnight(at) < midnight(now) : at.getTime() < now.getTime()
}
