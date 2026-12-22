// This machine lifted apart, for the note about it (ApProp3D): processor, memory and disk over
// one another on their boards, each with a row of lamps that says how full it is and the dotted
// lines along which it was lifted off the one below; as many bars of memory are lit as are in
// use, and the disk shows its full part as a sector of its platter. Nothing in here moves, so it
// is drawn once and again only when a value has moved a lamp; what turns, the fan and the disk,
// lies flat over it (ApMachineTurning).
import QtQuick
import QtQuick3D

Node {
    id: machine

    /// The picture it stands in (ApProp3D)
    required property var picture
    readonly property var full: [0, 1, 2].map(i => Math.max(0, Math.min(1, picture.shares[i] || 0)))
    /// As text, so that the meshes are made again only when one of them has changed
    readonly property string lamps: full.map(s => Math.max(s > 0.01 ? 1 : 0, Math.round(s * 8))).join()
    readonly property string hot: full.map(s => s >= 0.85 ? 1 : 0).join()
    readonly property real sector: Math.round(full[2] * 100) / 100
    /// How high the boards of processor, memory and disk lie
    readonly property var floors: [216, 108, 0]
    readonly property string dark: String(picture.dark)
    readonly property string unlit: "#b4b9c0"

    function eight(make) { return [0, 1, 2, 3, 4, 5, 6, 7].map(make) }

    // The boards on their dark rims, and what stands on them
    ApBlocks3D {
        parts: {
            const hot = machine.hot.split(",").map(Number), out = [{ at: [0, -22, 0], size: [150, 4, 130], colour: "#dfe2e8" }]
            machine.floors.forEach((y, i) => out.push(
                { at: [0, y, 0], size: [110, 8, 90], colour: hot[i] ? "#ffe3cf" : "#f1f2f5" },
                { at: [0, y - 5, 0], size: [114, 3, 94], colour: machine.dark }))
            // The disk: its platter, the hub and the arm over it
            out.push({ at: [-10, 7, 0], size: [72, 5, 72], colour: "#d3d7dd", round: true },
                { at: [-10, 10, 0], size: [18, 5, 18], colour: machine.dark, round: true },
                Object.assign({ colour: "#5a5f66" }, machine.picture.arm),
                { at: [30, 9, 30], size: [11, 8, 11], colour: machine.dark, round: true })
            // The memory: eight bars in their sockets
            machine.eight(i => out.push({ at: [-10, 113.5, 31.5 - i * 9], size: [80, 3, 6], colour: machine.dark },
                { at: [-10, 123, 31.5 - i * 9], size: [74, 16, 3], colour: "#2f3338" }))
            // The processor: its socket, the cooler with its ribs, and the bed of the fan
            out.push({ at: [-10, 222, 0], size: [58, 4, 58], colour: machine.dark })
            for (let i = 0; i < 7; i++) out.push({ at: [-10, 233, -21 + i * 7], size: [48, 18, 3], colour: hot[0] ? "#ffc9a3" : "#cfd3d9" })
            out.push({ at: [-10, 244.5, 0], size: [46, 5, 46], colour: "#2f3338", round: true })
            return out
        }
    }
    // Lamps and bars of memory: dark, or lit in the cyan of the house, or in orange on a part
    // that is nearly full
    function lampsOf(state) {
        const lit = lamps.split(",").map(Number), hot = hot3(), out = []
        const colour = state === "off" ? "" : String(state === "hot" ? picture.hot : picture.cyan)
        const shows = (part, i) => i < lit[part] ? state === (hot[part] ? "hot" : "on") : state === "off"
        floors.forEach((y, part) => eight(i => {
            if (shows(part, i)) out.push({ at: [47, y + 5.5, 31.5 - i * 9], size: [7, 3, 6.4], colour: colour || unlit })
        }))
        eight(i => { if (shows(1, i)) out.push({ at: [-10, 132, 31.5 - i * 9], size: [74, 2.4, 3.4], colour: colour || "#c9cdd3" }) })
        return out
    }
    function hot3() { return hot.split(",").map(Number) }
    component Lamps: ApBlocks3D { castsShadows: false }
    Lamps { parts: machine.lampsOf("off") }
    Lamps { parts: machine.lampsOf("on"); glow: Qt.darker(machine.picture.cyan, 1.4) }
    Lamps { parts: machine.lampsOf("hot"); glow: Qt.darker(machine.picture.hot, 1.4) }
    // How much of the disk is full
    Lamps {
        readonly property bool hot: machine.hot.endsWith("1")
        look.lighting: PrincipledMaterial.NoLighting
        parts: machine.sector > 0 ? [{ at: [-10, 9.65, 0], size: [67.8, 0.2, 67.8], colour: String(hot ? "#e28d34" : "#57cbc4"), round: true, share: machine.sector }] : []
    }
    // The dotted lines. The one at the corner nearest to the eye runs down before the disk:
    // its lower half is drawn over what turns there (ApMachineTurning)
    Lamps {
        glow: Qt.darker(machine.picture.cyan, 2)
        parts: {
            const out = []
            for (const y of [216, 108]) for (const [x, z] of [[55, 45], [55, -45], [-55, 45]])
                if (y === 216 || x < 0 || z < 0) machine.eight(i => out.push({ at: [x, y - 14 - i * 11, z], size: [3, 3, 3], colour: String(machine.picture.cyan) }))
            return out
        }
    }
}
