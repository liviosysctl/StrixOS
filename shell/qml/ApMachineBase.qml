// This machine as the note about it (ApNoteSystem) and its own slide (ApSlideSystem) tell it.
import QtQuick

ApNoteBase {
    id: machine

    readonly property var parts: [
        { name: "Processor", value: ap.cpu || 0 }, { name: "Memory", value: ap.memShare || 0 }, { name: "Disk", value: ap.disk || 0 }
    ]
    readonly property string health: parts[2].value >= 0.85 ? "is low on disk." : parts[1].value >= 0.85 ? "is low on memory."
        : parts[0].value >= 0.85 ? "is working hard." : "is at ease."

    function percent(share) { return Math.round(share * 100) + " %" }
    function gib(bytes) { const g = bytes / 1073741824; return (g >= 100 ? Math.round(g) : g.toFixed(1)) + "" }
    /// "3 days and 4 hours", "5 hours and 12 minutes", "40 minutes"
    function span(seconds) {
        const d = Math.floor(seconds / 86400), h = Math.floor(seconds % 86400 / 3600), m = Math.floor(seconds % 3600 / 60)
        const some = (n, one) => n + " " + one + (n === 1 ? "" : "s")
        return d > 0 ? some(d, "day") + " and " + some(h, "hour") : h > 0 ? some(h, "hour") + " and " + some(m, "minute") : some(m, "minute")
    }
}
