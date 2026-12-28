// What the shell says about the jobs of the machine: how far one is, and how it ended, read from the
// state packages/tools writes (/run/strix/update.json and store.json, job.rs). The window Strix, which
// shows a job in full, has words of its own. Tested by tests/job-words.js.
.pragma library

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

if (typeof module !== "undefined") module.exports = { course, share, farewell }
