// How the widgets write amounts, times and days: the same everywhere.
.pragma library

const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

/// An amount of bytes as [number, unit]
function amount(bytes) {
    return bytes >= 9.995e11 ? [(bytes / 1e12).toFixed(bytes >= 9.95e12 ? 0 : 1), "TB"] : bytes >= 9.95e9 ? [String(Math.round(bytes / 1e9)), "GB"] : bytes >= 9.995e8 ? [(bytes / 1e9).toFixed(1), "GB"] : [String(Math.round(bytes / 1e6)), "MB"]
}
function size(bytes) { return amount(bytes).join(" ") }
/// Bytes a second as [number, unit]
function rate(bytes) {
    return bytes >= 9.995e8 ? [(bytes / 1e9).toFixed(1), "GB/s"] : bytes >= 9.995e5 ? [(bytes / 1e6).toFixed(bytes >= 9.95e6 ? 0 : 1), "MB/s"] : [String(Math.round(bytes / 1e3)), "KB/s"]
}
/// Used of all, in the unit of all: "17.5 of 33 GB"
function of(used, all) {
    if (all >= 9.995e11 && used < 9.995e11) return size(used) + " of " + size(all)
    const a = amount(all), n = used / (a[1] === "TB" ? 1e12 : a[1] === "GB" ? 1e9 : 1e6)
    return (n < 100 && a[1] !== "MB" ? n.toFixed(1) : Math.round(n)) + " of " + a[0] + " " + a[1]
}
/// The same for memory, whose sizes are powers of two: a machine with 32 GB says 32 and not 34
function ofMemory(used, all) {
    const g = 1024 * 1024 * 1024, whole = all / g
    return (used / g).toFixed(used / g < 100 ? 1 : 0) + " of " + (whole >= 3 ? Math.round(whole) : whole.toFixed(1)) + " GB"
}
function memory(bytes) {
    const m = bytes / 1048576
    return m >= 1000 ? (m / 1024).toFixed(m < 10235 ? 1 : 0) + " GB" : Math.round(m) + " MB"
}
/// A stretch of time in the two largest units: "4 h 12 min", "3 days 4 h"
function span(seconds) {
    const m = Math.round(seconds / 60), h = Math.floor(m / 60), d = Math.floor(h / 24)
    if (d >= 1) return d + (d === 1 ? " day" : " days") + (h % 24 && d < 10 ? " " + h % 24 + " h" : "")
    return h >= 1 ? h + " h" + (m % 60 ? " " + m % 60 + " min" : "") : m + " min"
}
function percent(share) { return String(Math.round(100 * share)) }
function clock(date) { return String(date.getHours()).padStart(2, "0") + ":" + String(date.getMinutes()).padStart(2, "0") }
function startOf(date) { return new Date(date.getFullYear(), date.getMonth(), date.getDate()) }
/// Whole days from one date to another, by the calendar
function daysTo(from, to) { return Math.round((Date.UTC(to.getFullYear(), to.getMonth(), to.getDate()) - Date.UTC(from.getFullYear(), from.getMonth(), from.getDate())) / 86400000) }
/// "Today", "Tomorrow", "Friday", "24 December"
function day(date, now) {
    const n = daysTo(now, date)
    return n === 0 ? "Today" : n === 1 ? "Tomorrow" : n === -1 ? "Yesterday" : n > 1 && n < 7 ? DAYS[date.getDay()] : date.getDate() + " " + MONTHS[date.getMonth()] + (date.getFullYear() !== now.getFullYear() && Math.abs(n) > 300 ? " " + date.getFullYear() : "")
}
/// How long ago, or since when: "just now", "20 min ago", "yesterday", "12 December"
function ago(date, now) {
    const s = (now.getTime() - date.getTime()) / 1000
    if (s < 60) return "just now"
    if (s < 3600) return Math.floor(s / 60) + " min ago"
    if (daysTo(date, now) === 0) return Math.floor(s / 3600) + " h ago"
    const n = daysTo(date, now)
    return n === 1 ? "yesterday" : n < 7 ? n + " days ago" : date.getDate() + " " + MONTHS[date.getMonth()] + (date.getFullYear() !== now.getFullYear() ? " " + date.getFullYear() : "")
}
/// How long until: "in 25 min", "in 3 h"
function until(date, now) {
    const m = Math.round((date.getTime() - now.getTime()) / 60000)
    return m < 1 ? "now" : m < 60 ? "in " + m + " min" : "in " + Math.round(m / 60) + " h"
}
/// The number of the week (ISO 8601)
function week(date) {
    const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()))
    d.setUTCDate(d.getUTCDate() + 4 - (d.getUTCDay() || 7))
    return Math.ceil(((d - Date.UTC(d.getUTCFullYear(), 0, 1)) / 86400000 + 1) / 7)
}
