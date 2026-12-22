// The house itself, as the picture in three dimensions (ApScene3D) shows it: everything that
// stands still, as one solid. The base with the hole for the hatch, and in it for every network a
// room with a tiled floor, two tiled walls with dark tops, a pipe along the wall, a tray for the
// cables, and its name on the wall; the lines of the streets and the barrels behind the house.
// It is made again only when the rooms change, not when the data of the machines does.
import QtQuick
import QtQuick3D

Node {
    id: house

    /// The ApScene this belongs to, and how many units of the scene a side of a machine is
    required property var scene
    property real s: 100
    /// The material of all that is painted (ApScene3D)
    property var paint: null
    /// It throws its shadow, and its names are on the walls (a step after the house: ApScene3D)
    property bool casts: true
    /// The hole in the base for the hatch at the end of the conveyor: along u and v
    property rect hole: Qt.rect(0, 0, 0, 0)
    /// The opening of the round door in the test chamber's left wall: where its middle is, half
    /// its width and its height
    property real doorZ: 1.2
    property real doorHalf: 0.62
    property real doorHigh: 1.46

    readonly property real wall: 0.16
    readonly property string tops: "#4b4f54"
    /// What the house looks like depends on nothing but this: as text, since the plan is a new
    /// object every time the data comes
    readonly property string key: JSON.stringify({ maxU: scene.plan.maxU, maxV: scene.plan.maxV, rows: scene.plan.rows,
        rooms: scene.plan.rooms.map(r => ({ net: r.net, u: r.u, v: r.v, w: r.w, row: r.row, chamber: !!r.chamber })) })
    readonly property var plan: JSON.parse(key)

    ApMesh3D {
        s: house.s
        materials: house.paint
        castsShadows: house.casts
        parts: house.ground().concat(...house.plan.rooms.map(r => house.room(r)))
    }
    ApLabels3D {
        visible: house.casts && labels.length > 0
        s: house.s
        cell: Qt.size(2.9, 0.6)
        sharp: Math.max(64, Math.min(192, Math.ceil(house.scene.plan.k / 16) * 32))
        letters: 0.5
        labels: house.plan.rooms.map(r => {
            // On the tiles over the machines, where nobody walks past and no wall is in front;
            // in the test chamber over the portals
            const h = r.chamber ? 1.47 : 1.075, x = r.u + 0.14, z = r.v + 0.004
            return { word: r.net, ink: "#33363d", face: [[x, h - 0.3, z], [x + 2.9, h - 0.3, z], [x + 2.9, h + 0.3, z], [x, h + 0.3, z]] }
        })
    }

    /// The base in four pieces around the shaft of the hatch (a real hole, so what falls in is
    /// hidden by its near rims as it would be), the lines of the streets, the barrels
    function ground() {
        const out = [], u0 = -0.6, u1 = plan.maxU, v0 = -0.6, v1 = plan.maxV, high = scene.baseH, h = hole
        const slab = (a, b, c, d) => out.push({ at: [(a + b) / 2, -high / 2 - 0.03, (c + d) / 2], size: [b - a, high, d - c], colour: "#b4b8c0" })
        slab(u0, h.x, v0, v1)
        slab(h.x + h.width, u1, v0, v1)
        slab(h.x, h.x + h.width, v0, h.y)
        slab(h.x, h.x + h.width, h.y + h.height, v1)
        // One street behind every row but the first
        for (let i = 0; i < Math.max(1, plan.rows - 1); i++) {
            const z = i * (scene.deep + scene.street) + scene.deep
            for (const at of [z + 0.2, z + scene.street - 0.36])
                out.push({ at: [u1 / 2 - 0.3, 0.005, at], size: [u1 - 0.4, 0.01, 0.07], colour: "#e8c53f", sides: "t" })
        }
        for (let i = 0; i < 5; i++)
            out.push({ tube: "y", at: [u1 - 1.1 - (i % 3) * 0.5 - (i > 2 ? 0.25 : 0), 0.3, scene.deep + 0.62 + (i > 2 ? 0.46 : 0)], r: 0.21, long: 0.6, colour: "#666e79" })
        return out
    }
    function room(r) {
        const out = [], w = r.w, d = scene.deep, h = scene.wallH, t = wall
        const first = !plan.rooms.some(o => o.row === r.row && o.u < r.u)
        out.push({ at: [r.u + w / 2, -0.015, r.v + d / 2], size: [w, 0.03, d], tiled: true, sides: "tf" })
        // The wall behind, and its dark top
        out.push({ at: [r.u + w / 2 - t / 2, h / 2, r.v - t / 2], size: [w + t, h, t], tiled: true, sides: "trfk" })
        out.push({ at: [r.u + w / 2 - t / 2, h + 0.03, r.v - t / 2], size: [w + t + 0.04, 0.06, t + 0.04], colour: tops })
        // The wall on the left, in pieces from z0 to z1, each from h0 up to h1; with `top` a
        // dark top on it
        const left = (z0, z1, h0, h1, top) => {
            out.push({ at: [r.u - t / 2, (h0 + h1) / 2, r.v + (z0 + z1) / 2], size: [t, h1 - h0, z1 - z0], tiled: true, sides: h0 > 0 ? "trflkb" : "trflk" })
            if (top) out.push({ at: [r.u - t / 2, h1 + 0.03, r.v + (z0 + z1) / 2], size: [t + 0.04, 0.06, z1 - z0 + 0.04], colour: tops })
        }
        if (r.chamber) {
            // The opening of the round door: a piece either side, one over it
            left(0, doorZ - doorHalf, 0, h)
            left(doorZ + doorHalf, d, 0, h)
            left(doorZ - doorHalf, doorZ + doorHalf, doorHigh, h)
            out.push({ at: [r.u - t / 2, h + 0.03, r.v + d / 2], size: [t + 0.04, 0.06, d + 0.04], colour: tops })
            return out
        }
        if (first) left(0, d, 0, h, true)
        else {
            // Between two rooms the wall is cut away in front, as a drawing of a building cut
            // open does it: behind it stands the last machine of the room before
            left(0, scene.cutAt, 0, h, true)
            left(scene.cutAt, d, 0, scene.cutH, true)
        }
        // A pipe along the wall, and the tray the cables of the machines run in
        out.push({ tube: "x", at: [r.u + w / 2, h - 0.3, r.v + 0.1], r: 0.05, long: w - 0.3, colour: "#666c75" })
        out.push({ at: [r.u + w / 2, 0.04, r.v + 0.36], size: [w - 0.8, 0.08, 0.2], colour: "#5a5f66" })
        return out
    }
}
