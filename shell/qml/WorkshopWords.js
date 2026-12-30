.pragma library
// How the window Workshop says times and names.

const kinds = [{ id: "working", title: "While working" }, { id: "main", title: "Before main" }, { id: "rollout", title: "Before a rollout" }, { id: "large", title: "The large run" }]
function kind(id) { return kinds.find(k => k.id === id)?.title ?? "" }

function two(n) { return String(n).padStart(2, "0") }
/// Seconds as 6:41, hours as 1:06:41
function clock(secs) {
    const s = Math.max(0, Math.floor(secs)), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
    return (h > 0 ? h + ":" + two(m) : m) + ":" + two(s % 60)
}
function took(secs) { return secs < 1 ? "under 1 s" : secs < 60 ? Math.round(secs) + " s" : clock(secs) + (secs < 3600 ? " min" : " h") }

const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
/// How many midnights lie between the two
function nights(at, now) { const day = ms => { const d = new Date(ms); return Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000 }; return day(now) - day(at) }
function hour(at) { const d = new Date(at); return two(d.getHours()) + ":" + two(d.getMinutes()) }
function day(at, now) {
    const n = nights(at, now), d = new Date(at)
    return n === 0 ? "Today" : n === 1 ? "Yesterday" : n === -1 ? "Tomorrow" : days[d.getDay()] + " " + d.getDate() + " " + months[d.getMonth()]
}
function when(at, now) {
    const min = Math.floor((now - at) / 60000)
    return min < 1 ? "now" : min < 60 ? min + " min ago" : day(at, now) + ", " + hour(at)
}
/// ~/homelab instead of /home/me/homelab
function short(path, home) { return home && (path === home || path.startsWith(home + "/")) ? "~" + path.slice(home.length) : path }
function last(path) { return path.replace(/\/+$/, "").split("/").pop() }
