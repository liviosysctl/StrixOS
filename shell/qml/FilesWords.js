.pragma library
// Sizes, times and kinds in words.

function size(n) {
    if (n === null || n === undefined) return ""
    if (n < 1000) return n + " B"
    const units = ["kB", "MB", "GB", "TB"]
    let i = -1
    do { n /= 1000; i++ } while (n >= 999.5 && i < units.length - 1)
    return (n < 10 ? n.toFixed(1) : Math.round(n)) + " " + units[i]
}
const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
function two(n) { return String(n).padStart(2, "0") }
function when(seconds) {
    const d = new Date(seconds * 1000), now = new Date(), clock = two(d.getHours()) + ":" + two(d.getMinutes())
    const night = new Date(now.getFullYear(), now.getMonth(), now.getDate())
    const ago = Math.ceil((night - d) / 864e5)
    if (ago <= 0) return "Today " + clock
    if (ago === 1) return "Yesterday " + clock
    if (ago < 7) return days[d.getDay()] + " " + clock
    return d.getDate() + " " + months[d.getMonth()] + (d.getFullYear() === now.getFullYear() ? "" : " " + d.getFullYear())
}
function things(n) { return n === 1 ? "1 thing" : n + " things" }
function nameOf(path) { return path === "/" ? "/" : path.replace(/\/$/, "").split("/").pop() }
function folderOf(path) { const cut = path.lastIndexOf("/"); return cut <= 0 ? "/" : path.slice(0, cut) }
function join(folder, name) { return folder === "/" ? "/" + name : folder + "/" + name }
function short(path, home) { return path === home ? "~" : path.startsWith(home + "/") ? "~" + path.slice(home.length) : path }
function ending(name) { const cut = name.lastIndexOf("."); return cut > 0 ? name.slice(cut + 1) : "" }
/// Behind a cable or in the network: nothing big is read from there unasked
function far(path) { return path.includes("/gvfs/") }
function url(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/") }
function local(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }

const icons = { folder: "folder", image: "image", video: "video", audio: "music", archive: "archive", text: "file-text", code: "square-terminal", sheet: "layout-grid", slides: "monitor", document: "file-text", pdf: "book-open", disk: "disc-3", model: "package", other: "file" }
const names = { folder: "Folder", image: "Picture", video: "Video", audio: "Sound", archive: "Archive", text: "Text", code: "Code", sheet: "Sheet", slides: "Slides", document: "Document", pdf: "PDF", disk: "Disk image", model: "3D model", other: "File" }
// The colours one knows these files by, as in the chat
const colours = { sheet: "#1f7a4d", slides: "#b9502a", document: "#2f62b5", pdf: "#b3302a", text: "#5d5b57", code: "#4a5568", archive: "#7a5c2e", audio: "#6b4a86", video: "#3b5f73", disk: "#4d4d55", model: "#3f6f68", image: "#5b6a3a", other: "#55534f" }

function order(entries, by, down) {
    const names = new Intl_less()
    const key = { name: (a, b) => names.compare(a.name, b.name), time: (a, b) => b.time - a.time || names.compare(a.name, b.name), size: (a, b) => (b.size ?? -1) - (a.size ?? -1) || names.compare(a.name, b.name) }[by]
    return entries.slice().sort((a, b) => (b.folder - a.folder) || (down ? -1 : 1) * key(a, b))
}
// "Bild 2" stands before "Bild 10"
function Intl_less() {
    this.compare = (a, b) => {
        const x = a.toLowerCase().match(/\d+|\D+/g) ?? [], y = b.toLowerCase().match(/\d+|\D+/g) ?? []
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            if (x[i] === y[i]) continue
            const p = Number(x[i]), q = Number(y[i])
            if (!isNaN(p) && !isNaN(q) && p !== q) return p - q
            return x[i] < y[i] ? -1 : 1
        }
        return x.length - y.length
    }
}
