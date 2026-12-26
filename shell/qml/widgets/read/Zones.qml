// The places of the time zone database that every machine has (zone.tab): their coordinates, for
// the sun, and their time, for the clocks of the world. Nothing is asked over the network.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// { zone, city, area, lat, lon }, by city
    property var places: []
    /// The zone this machine keeps, "Europe/Zurich"
    property string here: ""
    /// Minutes ahead of UTC, by zone, as asked with `need`
    property var offsets: ({})
    property var needed: ({})

    function city(zone) { return String(zone).split("/").pop().replace(/_/g, " ") }
    function place(zone) { return root.places.find(p => p.zone === zone) || null }
    /// The places whose city, zone or area holds the words, those that begin with them first
    function find(words, count) {
        const w = String(words).trim().toLowerCase()
        if (w === "") return []
        const starts = root.places.filter(p => p.city.toLowerCase().startsWith(w))
        return starts.concat(root.places.filter(p => !starts.includes(p) && (p.zone.replace(/_/g, " ") + " " + p.area).toLowerCase().includes(w))).slice(0, count || 6)
    }
    /// The time of a zone as a date whose local fields read like the clock there
    function timeIn(zone, now) {
        const o = root.offsets[zone]
        return o === undefined ? null : new Date(now.getTime() + (o + now.getTimezoneOffset()) * 60000)
    }
    /// Somebody shows these zones: their offsets are asked for
    function need(zones) {
        let more = false
        const next = Object.assign({}, root.needed)
        for (const z of zones) if (/^[A-Za-z0-9_+\/-]+$/.test(z) && !next[z]) { next[z] = true; more = true }
        if (!more) return
        root.needed = next
        ask.start()
    }

    /// The zone of this machine may be another one now (Settings › Date and time)
    function look() { if (root.on) which.running = true }

    // The offsets change with summer time, and a traveller changes the zone: asked again on every whole hour
    SystemClock { id: hour; enabled: root.on; precision: SystemClock.Hours; onHoursChanged: { root.look(); if (Object.keys(root.needed).length) ask.start() } }
    Timer { id: ask; interval: 30; onTriggered: { if (offset.running) ask.restart(); else { offset.command = ["sh", "-c", "for z in \"$@\"; do echo \"$z $(TZ=$z date +%z)\"; done", "sh"].concat(Object.keys(root.needed)); offset.running = true } } }
    Process {
        id: offset
        stdout: StdioCollector {
            onStreamFinished: {
                const next = {}
                for (const line of text.split("\n")) {
                    const m = line.match(/^(\S+) ([+-])(\d\d)(\d\d)$/)
                    if (m) next[m[1]] = (m[2] === "-" ? -1 : 1) * (Number(m[3]) * 60 + Number(m[4]))
                }
                root.offsets = next
            }
        }
    }

    // The table, once, and the zone in use
    onOnChanged: if (on && root.here === "") { table.path = "/etc/zoneinfo/zone.tab"; which.running = true }
    Process {
        id: which
        command: ["readlink", "/etc/localtime"]
        stdout: StdioCollector { onStreamFinished: root.here = text.trim().replace(/^.*zoneinfo\//, "") || "Etc/UTC" }
    }
    FileView {
        id: table
        printErrors: false
        onLoaded: {
            const degrees = t => { const m = /^([+-])(\d+)$/.exec(t), d = m[2], w = d.length % 2 ? 3 : 2
                return (m[1] === "-" ? -1 : 1) * (Number(d.slice(0, w)) + Number(d.slice(w, w + 2)) / 60 + (Number(d.slice(w + 2)) || 0) / 3600) }
            const out = []
            for (const line of text().split("\n")) {
                const f = line.split("\t")
                if (line.startsWith("#") || f.length < 3) continue
                const m = /^([+-]\d+)([+-]\d+)$/.exec(f[1])
                if (m) out.push({ zone: f[2], city: root.city(f[2]), area: f[2].split("/")[0], lat: degrees(m[1]), lon: degrees(m[2]) })
            }
            root.places = out.sort((a, b) => a.city < b.city ? -1 : 1)
        }
    }
}
