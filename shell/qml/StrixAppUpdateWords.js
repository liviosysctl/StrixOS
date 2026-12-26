// What the update and the store say about their jobs, in words and figures: read from the state
// packages/tools writes (/run/strix/update.json and store.json, job.rs). Tested by
// tests/strix-app-words.js.
.pragma library

/// Bytes as one reads them
function size(bytes) {
    const n = Number(bytes) || 0
    if (n >= 1e9) return (n / 1e9).toFixed(n >= 1e10 ? 0 : 1) + " GB"
    if (n >= 1e6) return Math.round(n / 1e6) + " MB"
    return n > 0 ? "less than 1 MB" : "0 MB"
}

/// One of two or more: many(1, "change") is "1 change"
function many(n, word) { return n + " " + word + (n === 1 ? "" : "s") }

/// A list in one line, each once and no longer than one reads: "MIT, BSD, Apache and 9 more"
function few(names, most) {
    const each = Array.from(new Set(names || []))
    return each.length <= most + 1 ? each.join(", ") : each.slice(0, most).join(", ") + " and " + (each.length - most) + " more"
}

/// What a version brings, by the parts of the desktop: [{ title, lines }]. What a version before
/// this one wrote knows no parts, and has the groups of the changelog instead.
function parts(news) {
    if (!news) return []
    if (Array.isArray(news.parts)) return news.parts.map(p => ({ title: p.part, lines: p.lines }))
    return [["New", news.added], ["Changed", news.changed], ["Fixed", news.fixed]].filter(g => (g[1] || []).length > 0).map(g => ({ title: g[0], lines: g[1] }))
}

/// Seconds as one says them: "40 seconds", "12 minutes", "1 hour 5 minutes"
function span(seconds) {
    const s = Math.max(0, Math.round(seconds))
    if (s < 60) return many(s, "second")
    const m = Math.floor(s / 60)
    if (m < 60) return many(m, "minute")
    return many(Math.floor(m / 60), "hour") + (m % 60 > 0 ? " " + many(m % 60, "minute") : "")
}

/// The step a job is at, or the one it stopped at
function step(job) {
    return ((job && job.steps) || []).find(s => s.state === "now" || s.state === "failed") || null
}

/// The steps in one word each, for the narrow place under their strokes
const short = { wait: "Wait", look: "Look up", themes: "Themes", fetch: "Fetch", build: "Build", switch: "Switch", check: "Check", firmware: "Firmware" }

/// The whole way of a job: the names of its steps, how far it is on all of them (0 to 1), what it is
/// at and how that stands. What is not needed is no step of it. A step nobody knows the share of has begun
function course(job) {
    const all = ((job && job.steps) || []).filter(s => s.state !== "skipped"), n = all.length
    const at = all.findIndex(s => s.state === "now" || s.state === "failed")
    const done = at < 0 ? all.filter(s => s.state === "done").length : at
    const part = at < 0 ? 0 : all[at].step === "build" ? Math.min(0.98, Math.max(0.02, share(job))) : 0.02
    const over = job && job.end, stopped = !!over && over.code === 130
    return {
        names: all.map(s => short[s.step] || s.title || s.step),
        share: n === 0 ? 0 : (done + part) / n,
        title: at < 0 ? "" : all[at].title || "",
        word: at < 0 ? "" : (stopped ? "Stopped at step " : over ? "Failed at step " : "Step ") + (at + 1) + (over ? "" : " of " + n),
        status: over && over.code !== 0 && !stopped ? "failed" : n > 0 && done === n ? "passed" : "running"
    }
}

/// How far the download and the build are, 0 to 1; -1 while nobody knows how much there is
function share(job) {
    const p = (job && job.progress) || {}, all = (p.builds || 0) + (p.fetches || 0)
    if (all === 0) return -1
    const bytes = p.total_bytes > 0 ? Math.min(1, p.bytes / p.total_bytes) : (p.fetches > 0 ? p.fetched / p.fetches : 1)
    const parts = [p.fetches > 0 ? bytes : null, p.builds > 0 ? p.built / p.builds : null].filter(x => x !== null)
    return Math.max(0, Math.min(1, parts.reduce((a, b) => a + b, 0) / parts.length))
}

/// The figures of that, each a fact of its own
function figures(job) {
    const p = (job && job.progress) || {}, out = []
    if (p.total_bytes > 0) out.push(size(p.bytes) + " of " + size(Math.max(p.bytes, p.total_bytes)) + " downloaded")
    else if (p.fetches > 0) out.push(p.fetched + " of " + p.fetches + " downloaded")
    if (p.builds > 0) out.push(p.built + " of " + p.builds + " built")
    return out
}

/// It can be stopped without harm: before the switch nothing has changed yet
function stoppable(job) {
    const at = step(job)
    return !!job && !job.end && !!at && ["wait", "look", "themes", "fetch", "build"].indexOf(at.step) >= 0
}

/// A job in few words for a row of a list
function brief(job) {
    const at = step(job)
    if (!at) return "Starting"
    if (at.step === "build") {
        const s = share(job)
        return s < 0 ? "Getting ready" : Math.round(s * 100) + " %"
    }
    return at.step === "wait" ? "Waiting" : at.step === "switch" ? "Finishing" : "Looking it up"
}

/// What a notification says when a job is over: { title, text, urgent }, null for one that was
/// stopped by hand
function farewell(job, name) {
    if (!job || !job.end || job.end.code === 130) return null
    const well = job.end.code === 0, why = job.end.message || ""
    const restart = (job.restart || []).length > 0 ? "Restart the computer when it suits you." : ""
    if (job.kind === "install") return well ? { title: name + " is installed", text: "It is ready to use." } : { title: name + " was not installed", text: why }
    if (job.kind === "remove") return well ? { title: name + " was removed", text: "" } : { title: name + " was not removed", text: why }
    if (job.kind === "back") return well ? { title: "Version " + job.subject + " runs", text: restart || "The one from before stays on this computer." } : { title: "Going back did not work", text: why, urgent: true }
    if (job.end.code === 7) return { title: "The update was undone", text: "The desktop did not start with the new version. The one before it runs again.", urgent: true }
    if (!well) return { title: "The update did not work", text: why }
    return job.from !== "" && job.from === job.to ? { title: "Strix is up to date", text: restart } : { title: "Strix is updated", text: restart || "See what is new." }
}

if (typeof module !== "undefined") module.exports = { size, many, few, parts, span, step, course, share, figures, stoppable, brief, farewell }
