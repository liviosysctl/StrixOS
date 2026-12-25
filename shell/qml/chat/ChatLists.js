// What the chat does with its lists and its figures: putting a thing in its place, the order of the
// talks, times, costs and sizes in words. Nothing here knows the window. Tested by tests/chat.js.
.pragma library

const WEEK = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
const LONG = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
const YEAR = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

/// The list with a thing in it: in the place of the one with its id, else at the end
function put(list, thing) {
    const at = list.findIndex(t => t.id === thing.id)
    if (at < 0) return list.concat([thing])
    const out = list.slice()
    out[at] = Object.assign({}, out[at], thing)
    return out
}
function without(list, id) { return list.filter(t => t.id !== id) }
/// Pinned talks first, then the one that was written in last
function ordered(talks) {
    return talks.slice().sort((a, b) => (b.pinned === true) - (a.pinned === true) || String(b.updated_at).localeCompare(String(a.updated_at)))
}
/// The talks as the list at the left shows them: a question on the side stands under its talk
function nested(talks) {
    const all = ordered(talks), out = []
    const under = {}
    for (const t of all) if (t.parent && all.some(p => p.id === t.parent.talk)) (under[t.parent.talk] = under[t.parent.talk] || []).push(t)
    for (const t of all) {
        if (t.parent && under[t.parent.talk]) continue
        out.push(t)
        for (const u of under[t.id] || []) out.push(u)
    }
    return out
}

/// Makes the keys of a ListModel these, in this order, and leaves the rows that stay as they are:
/// what is drawn, and the focus in it, stays too
function sync(model, keys) {
    for (let i = model.count - 1; i >= 0; i--) if (keys.indexOf(model.get(i).key) < 0) model.remove(i)
    keys.forEach((key, i) => {
        if (i < model.count && model.get(i).key === key) return
        for (let k = i + 1; k < model.count; k++) if (model.get(k).key === key) { model.move(k, i, 1); return }
        model.insert(i, { key: key })
    })
}

function two(n) { return (n < 10 ? "0" : "") + n }
function day(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
function daysAgo(d, now) { return Math.round((day(now) - day(d)) / 86400000) }
function hour(d) { return two(d.getHours()) + ":" + two(d.getMinutes()) }
/// When something was, as short as it can be said: "now", "09:14", "Thu", "18 Dec", "18 Dec 2025"
function when(iso, now) {
    if (!iso) return ""
    const d = new Date(iso), n = now || new Date()
    if (isNaN(d.getTime())) return ""
    if (Math.abs(n - d) < 60000) return "now"
    const ago = daysAgo(d, n)
    return ago === 0 ? hour(d) : ago > 0 && ago < 7 ? WEEK[d.getDay()] : d.getDate() + " " + YEAR[d.getMonth()] + (d.getFullYear() === n.getFullYear() ? "" : " " + d.getFullYear())
}
/// The same with the hour, where one looks closer: "Thu, 09:14"
function moment(iso, now) {
    const short = when(iso, now)
    return short === "" || short === "now" || /:/.test(short) ? short : short + ", " + hour(new Date(iso))
}

function clock(iso) { const d = new Date(iso); return isNaN(d.getTime()) ? "" : hour(d) }
/// "2026-12-24" as "24 December"
function dayed(iso) { const d = new Date(iso + "T00:00"); return isNaN(d.getTime()) ? String(iso) : d.getDate() + " " + MONTHS[d.getMonth()] }

function francs(n) { return "Fr. " + (Number(n) || 0).toFixed(2) }
/// How long something took, from milliseconds: "0.4 s", "20 s", "2 min 5 s"
function took(ms) {
    if (!(ms > 0)) return ""
    if (ms < 1000) return (ms / 1000).toFixed(1) + " s"
    const s = Math.round(ms / 1000)
    return s < 60 ? s + " s" : Math.floor(s / 60) + " min" + (s % 60 ? " " + s % 60 + " s" : "")
}
function size(bytes) {
    const n = Number(bytes) || 0
    return n < 1000 ? n + " B" : n < 1e6 ? Math.round(n / 1000) + " kB" : (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + " MB"
}
function count(n, one, many) { return n + " " + (n === 1 ? one : many || one + "s") }
/// The names of several in a sentence: "Wheatley, Atlas and GLaDOS"
function listed(names) {
    return names.length < 2 ? names.join("") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1]
}
/// The one line over an answer: what was done for it
function work(steps, ms) {
    const time = took(ms || steps.reduce((sum, s) => sum + (s.took || 0), 0))
    return count(steps.length, "step") + (time === "" ? "" : " in " + time)
}

// ------------------------------------------------------------------ jobs on a schedule
/// "weekdays 07:30" as { every, at, on }, or null: every is daily, weekdays, mon to sun, monthly, once
function schedule(when) {
    const s = String(when || "").trim()
    const once = s.match(/^once (\d{4}-\d\d-\d\d)T?\s?(\d\d:\d\d)/)
    if (once) return { every: "once", at: once[2], on: once[1] }
    const month = s.match(/^monthly (\d{1,2}) (\d\d:\d\d)$/)
    if (month) return { every: "monthly", at: month[2], on: month[1] }
    const m = s.match(/^(daily|weekdays|sun|mon|tue|wed|thu|fri|sat) (\d\d:\d\d)$/)
    return m ? { every: m[1], at: m[2], on: "" } : null
}
/// The other way round; "" when the hour or the day is none
function scheduled(s) {
    const t = String(s.at).trim().match(/^(\d{1,2})[:.]?(\d\d)$/)
    if (!t || +t[1] > 23 || +t[2] > 59) return ""
    const at = two(+t[1]) + ":" + t[2]
    if (s.every === "once") return /^\d{4}-\d\d-\d\d$/.test(s.on) ? "once " + s.on + "T" + at + ":00" : ""
    if (s.every === "monthly") return +s.on >= 1 && +s.on <= 31 ? "monthly " + (+s.on) + " " + at : ""
    return s.every + " " + at
}
/// "Weekdays at 07:30", "On day 1 of the month at 08:00"
function spoken(when) {
    const s = schedule(when)
    if (!s) return String(when || "")
    const n = WEEK.findIndex(d => d.toLowerCase() === s.every)
    if (s.every === "once") { const d = new Date(s.on + "T00:00"); return d.getDate() + " " + YEAR[d.getMonth()] + " at " + s.at }
    return (n >= 0 ? "Every " + LONG[n] : { daily: "Every day", weekdays: "Weekdays", monthly: "On day " + s.on + " of the month" }[s.every]) + " at " + s.at
}

// ------------------------------------------------------------------ a day as one types it
/// "fri", "tomorrow", "24.12.", "2026-12-24" as "2026-12-24"; "" when it is none
function dated(word, now) {
    const w = String(word).trim().toLowerCase(), n = now || new Date()
    const iso = d => d.getFullYear() + "-" + two(d.getMonth() + 1) + "-" + two(d.getDate())
    const plus = k => new Date(n.getFullYear(), n.getMonth(), n.getDate() + k)
    if (w === "today") return iso(plus(0))
    if (w === "tomorrow") return iso(plus(1))
    const at = w.length >= 3 ? LONG.findIndex(d => d.toLowerCase().startsWith(w)) : -1
    if (at >= 0) return iso(plus((at - n.getDay() + 7) % 7 || 7))
    const full = w.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/), short = w.match(/^(\d{1,2})\.(\d{1,2})\.?(\d{4})?$/)
    const d = full ? new Date(+full[1], +full[2] - 1, +full[3]) : short ? new Date(short[3] ? +short[3] : n.getFullYear(), +short[2] - 1, +short[1]) : null
    if (!d || d.getDate() !== +(full ? full[3] : short[1])) return ""
    return iso(short && !short[3] && d < plus(0) ? new Date(d.getFullYear() + 1, d.getMonth(), d.getDate()) : d)
}

/// The first sentence of an answer, for the title of what is made of it
function gist(text) {
    const plain = String(text).replace(/```[\s\S]*?(```|$)/g, " ").replace(/^\s*(#+|[-*+]|\d+[.)]|>)\s+/gm, "").replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/[*_`]+/g, "")
    const lines = plain.split("\n").map(l => l.trim()).filter(l => l !== "" && l.indexOf("|") !== 0)
    const said = [].concat(...lines.map(l => l.split(/[.!?]+(?:\s+|$)/))).filter(s => s !== "")
    // "Done." and "Right, okay." say nothing about it
    const one = said.find(s => s.length > 14) || said[0] || ""
    return one.length > 90 ? one.slice(0, 88).replace(/\s+\S*$/, "") + "…" : one
}

/// The piece of a text that was found, from at most ten letters before the first of the words on: in a
/// narrow line the word would else be cut off
function excerpt(found, sought) {
    const text = String(found || "").replace(/[`*#]+ ?/g, "").replace(/\s+/g, " ").trim(), small = text.toLowerCase()
    const at = Math.min(...String(sought || "").toLowerCase().split(/\s+/).filter(w => w !== "").map(w => small.indexOf(w)).filter(i => i >= 0))
    if (!isFinite(at) || at <= 10) return text
    const blank = text.slice(at - 10, at).indexOf(" ")
    return "…" + text.slice(at - 9 + blank)
}

/// The steps done at a computer, the newest first. One that still runs is told again once it is done, so
/// it is asked for from the last one that is finished
function finished(log) {
    let last = log.length > 0 ? log[0].n : 0
    for (const step of log) if (step.ok === null || step.ok === undefined) last = step.n - 1
    return last
}
function logged(log, more) {
    const fresh = {}
    for (const step of more) fresh[step.n] = step
    return more.concat(log.filter(s => !fresh[s.n])).sort((a, b) => b.n - a.n).slice(0, 200)
}

if (typeof module !== "undefined") module.exports = { put, without, ordered, nested, sync, when, moment, clock, dayed, francs, took, size, count, listed, work, schedule, scheduled, spoken, dated, gist, excerpt, finished, logged }
