// The machines of the homelab and whether they answer, as the Strix app knows them.
pragma Singleton
import QtQuick

Reader {
    id: root

    /// { name, state ("up", "down", "paused", "unknown"), cpu, memory, disk (shares or NaN), uptime in seconds }
    property var list: []
    /// Open incidents: { title, at }
    property var incidents: []
    property bool loaded: false
    readonly property string state: Lab.state === "ready" ? (loaded ? "ready" : "looking") : Lab.state
    /// Only what is watched can be up or down
    readonly property var watched: list.filter(m => m.state !== "unknown")
    readonly property var down: list.filter(m => m.state === "down")
    readonly property int up: list.filter(m => m.state === "up").length

    function share(value) { return typeof value === "number" ? value / 100 : NaN }
    function load() {
        Lab.call("homelab", {}, r => {
            if (!r) return
            const list = r.filter(a => a.status !== "planned" && a.status !== "retired").map(a => {
                const m = a.monitoring, s = m ? String(m.status) : ""
                return { name: (a.data && a.data.name) || a.title, state: s === "up" || s === "down" || s === "paused" ? s : "unknown",
                    cpu: m ? root.share(m.cpu) : NaN, memory: m ? root.share(m.memory) : NaN, disk: m ? root.share(m.disk) : NaN, uptime: m && m.uptime ? m.uptime : 0 }
            })
            const order = { down: 0, paused: 1, up: 2, unknown: 3 }
            list.sort((a, b) => order[a.state] - order[b.state] || (a.name < b.name ? -1 : 1))
            root.loaded = true
            if (JSON.stringify(list) !== JSON.stringify(root.list)) root.list = list
        })
        Lab.call("items", { kind: "incident", status: "open", limit: 20 }, r => { if (r) root.incidents = r.map(i => ({ title: i.title, at: new Date(i.created_at) })) })
    }
    Use { of: Lab; when: root.on }
    Timer { interval: 60000; running: root.on && Lab.ready; repeat: true; triggeredOnStart: true; onTriggered: root.load() }
}
