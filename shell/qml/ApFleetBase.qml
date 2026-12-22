// The machines of the lab as the note about them (ApNoteFacility) and their own slide
// (ApSlideFacility) tell them: which are up, and in which room (network) each stands.
import QtQuick

ApNoteBase {
    id: plant

    function short(a) { return ((a.data && a.data.name) || a.title || "").replace(/^DEG-/, "") }
    /// "up", "down", "planned", or "blind" where nothing watches it
    function state(a) {
        if (a.status === "planned") return "planned"
        const s = a.monitoring ? a.monitoring.status : ""
        return s === "up" || s === "down" ? s : "blind"
    }
    readonly property int count: ap.assets.length
    readonly property int up: ap.assets.filter(a => state(a) === "up").length
    /// The machines room by room, in the order the building has them (ApScene)
    readonly property var wards: {
        const order = [], by = {}
        for (const a of ap.assets) {
            const net = (a.data && a.data.vlan) || "other"
            if (!by[net]) { by[net] = []; order.push(net) }
            by[net].push(a)
        }
        return order.map((n, i) => ({ name: n, number: i + 1, machines: by[n] }))
    }
    readonly property string leadWords: count === 0 ? (signedIn ? "No machine" : "Signed out.") : count + (count === 1 ? " machine" : " machines")
    /// The sentence after that adds up: "18 run, one is down, three are planned."
    readonly property string saidWords: {
        if (count === 0) return signedIn ? "is known yet." : "The house is dark."
        if (up === count) return "in " + lower(words(wards.length)) + (wards.length === 1 ? " network. " : " networks. ") + "All run."
        const by = s => ap.assets.filter(a => state(a) === s).length, are = (n, what) => n === 0 ? [] : [lower(words(n)) + (n === 1 ? " is " : " are ") + what]
        const all = [up + (up === 1 ? " runs" : " run")].concat(are(by("down"), "down"), are(by("planned"), "planned"), are(by("blind"), "not watched"))
        return all.join(", ") + "."
    }
}
