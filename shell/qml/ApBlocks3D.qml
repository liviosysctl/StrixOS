// Many plain bodies as one model, for the small pictures of the notes (ApProp3D): boxes and
// round discs, each with a colour of its own, in one mesh and one material. A picture that is
// put together from a model per box asks the processor for four draw calls for every one of
// them, whenever anything in it moves; this one asks for four in all. The mesh is made anew
// only when `parts` changes.
//   ApBlocks3D { parts: [{ at: [0, 4, 0], size: [110, 8, 90], colour: "#f1f2f5" }] }
// A part is { at, size, colour } in units of the picture, `at` its middle, with
//   round: true    a disc as high as size[1] and as wide as size[0], standing upright
//   share: 0.36    with `round`: only that much of its top, clockwise from the back
//   turn: 38       turned about the upright through `pivot` ([x, z]; its own middle else), degrees
//   tile: [43, 48] tiles of that size on every side of a box, one of the picture of `look` each
//   cell: [u0, v0, u1, v1]   that piece of the picture of `look` on the front of a box
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

Model {
    id: blocks

    property var parts: []
    /// It gives off light of its own colour, as a lamp does
    property color glow: "#000000"
    /// What it is made of; several may share one
    property PrincipledMaterial look: PrincipledMaterial {
        roughness: 0.55
        metalness: 0
        emissiveFactor: Qt.vector3d(blocks.glow.r, blocks.glow.g, blocks.glow.b)
    }

    onPartsChanged: make()
    /// There is nothing to draw: a mesh cannot be made empty again, so it is hidden
    property bool empty: true

    // The six sides of a box: which way each looks, and its two edges
    readonly property var sides: [
        [[0, 1, 0], [1, 0, 0], [0, 0, -1]], [[0, -1, 0], [1, 0, 0], [0, 0, 1]], [[0, 0, 1], [1, 0, 0], [0, 1, 0]],
        [[0, 0, -1], [-1, 0, 0], [0, 1, 0]], [[1, 0, 0], [0, 0, -1], [0, 1, 0]], [[-1, 0, 0], [0, 0, 1], [0, 1, 0]]
    ]
    /// A colour of the screen as the light a mesh wants it in
    function light(c) {
        const one = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        return Qt.vector4d(one(c.r), one(c.g), one(c.b), 1)
    }
    function make() {
        const positions = [], normals = [], colors = [], uvs = [], indexes = [], known = {}
        for (const p of parts) {
            const key = String(p.colour)
            const colour = known[key] || (known[key] = light(Qt.color(key)))
            const a = (p.turn || 0) * Math.PI / 180, cos = Math.cos(a), sin = Math.sin(a)
            const pivot = p.pivot || [p.at[0], p.at[2]]
            // A corner of it, from its middle; the way it looks; its place in the picture
            const put = (x, y, z, n, u, v) => {
                const dx = p.at[0] + x - pivot[0], dz = p.at[2] + z - pivot[1]
                positions.push(Qt.vector3d(pivot[0] + dx * cos + dz * sin, p.at[1] + y, pivot[1] - dx * sin + dz * cos))
                normals.push(Qt.vector3d(n[0] * cos + n[2] * sin, n[1], -n[0] * sin + n[2] * cos))
                colors.push(colour)
                uvs.push(Qt.vector2d(u, v))
                return positions.length - 1
            }
            if (p.round) disc(p, put, indexes)
            else box(p, put, indexes)
        }
        mesh.positions = positions
        mesh.normals = normals
        mesh.colors = colors
        mesh.uv0s = uvs
        mesh.indexes = indexes
        empty = indexes.length === 0
    }
    function box(p, put, indexes) {
        const half = p.size.map(v => v / 2)
        for (let i = 0; i < 6; i++) {
            const [n, u, v] = sides[i]
            const along = e => 2 * Math.abs(e[0] * half[0] + e[1] * half[1] + e[2] * half[2])
            const from = p.cell && i === 2 ? [p.cell[0], p.cell[1]] : [0, 0]
            const to = p.tile ? [along(u) / p.tile[0], along(v) / p.tile[1]] : p.cell && i === 2 ? [p.cell[2], p.cell[3]] : from
            const corner = (s, t) => put((n[0] + u[0] * s + v[0] * t) * half[0], (n[1] + u[1] * s + v[1] * t) * half[1], (n[2] + u[2] * s + v[2] * t) * half[2],
                n, s < 0 ? from[0] : to[0], t < 0 ? from[1] : to[1])
            const o = corner(-1, -1)
            corner(1, -1)
            corner(1, 1)
            corner(-1, 1)
            indexes.push(o, o + 1, o + 2, o, o + 2, o + 3)
        }
    }
    function disc(p, put, indexes) {
        const w = p.size[0] / 2, h = p.size[1] / 2
        const whole = p.share === undefined, turn = 2 * Math.PI * (whole ? 1 : p.share), steps = Math.ceil(48 * turn / (2 * Math.PI))
        const up = [0, 1, 0], hub = put(0, h, 0, up, 0, 0), step = whole ? 3 : 1
        for (let i = 0; i <= steps; i++) {
            const t = turn * i / Math.max(1, steps), x = Math.sin(t), z = -Math.cos(t)
            const o = put(x * w, h, z * w, up, 0, 0)
            if (whole) {
                put(x * w, h, z * w, [x, 0, z], 0, 0)
                put(x * w, -h, z * w, [x, 0, z], 0, 0)
            }
            if (i === 0) continue
            indexes.push(hub, o, o - step)
            if (whole) indexes.push(o + 1, o - 1, o - 2, o + 1, o + 2, o - 1)
        }
    }

    visible: !empty
    geometry: ProceduralMesh { id: mesh }
    materials: [blocks.look]
}
