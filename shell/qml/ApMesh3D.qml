// One solid made of many plain parts: every part of the building that does not move by itself is
// drawn at once, with one material, instead of as a model, a material and a texture each. What the
// parts are is a list (`parts`), in sides of a machine (`s` units of the scene each):
//   { at: [x, y, z], size: [x, y, z], colour: "#rrggbb", tiled: true, sides: "trfl" }
//       a box around its middle, plain, or tiled as the walls of the test chambers are (a tile is
//       0.85 wide, and as high on a floor, half as high on a wall)
//   { tube: "x", at: [x, y, z], r: radius, long: length, colour: … }      a rod along x, y or z
//   { ring: [x, y, z], r: radius, wide: 0.05, colour: … }                 a flat ring on a floor
//   { face: [[x, y, z] × 4], uv: [left, top, right, bottom], colour: … }  a picture on a face, its
//       corners from the lower left round against the clock, its part of the texture from 0 to 1
// A colour is a name or a "#rrggbb", or a Qt.vector4d of light (linear, over 1 where it glows).
// The camera never moves: of a box only the sides it sees and the ones the light falls on are
// made (top, right, front, left), unless `sides` names others (k behind, b below) or all of them.
// The mesh is made again only when `parts` changes: keep that a list which changes only with
// what is to be seen.
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

Model {
    id: mesh

    property var parts: []
    /// Units of the scene for one side of a machine
    property real s: 100
    /// How large a tile is
    property real tile: 0.85

    geometry: ProceduralMesh { id: made }
    visible: parts.length > 0
    onPartsChanged: make()

    /// The colour of a vertex: the shader takes it as light, not as the screen's numbers. The tile's
    /// own ground is a little darker than white, and plain parts take their colour from there too
    readonly property real ground: 0.965
    property var lights: ({})
    function light(name) {
        if (name.w !== undefined) return name
        if (lights[name]) return lights[name]
        const c = Qt.color(name), up = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        return lights[name] = Qt.vector4d(up(c.r), up(c.g), up(c.b), c.a)
    }

    function make() {
        const at = [], normals = [], uvs = [], colours = [], order = []
        const k = mesh.s
        const face = (a, b, c, d, n, colour, u0, v0, u1, v1) => {
            const i = at.length
            at.push(a, b, c, d)
            normals.push(n, n, n, n)
            uvs.push(Qt.vector2d(u0, v0), Qt.vector2d(u1, v0), Qt.vector2d(u1, v1), Qt.vector2d(u0, v1))
            colours.push(colour, colour, colour, colour)
            order.push(i, i + 1, i + 2, i, i + 2, i + 3)
        }
        const up = Qt.vector3d(0, 1, 0), down = Qt.vector3d(0, -1, 0), right = Qt.vector3d(1, 0, 0), left = Qt.vector3d(-1, 0, 0),
            front = Qt.vector3d(0, 0, 1), back = Qt.vector3d(0, 0, -1)
        const box = p => {
            const x0 = (p.at[0] - p.size[0] / 2) * k, x1 = (p.at[0] + p.size[0] / 2) * k
            const y0 = (p.at[1] - p.size[1] / 2) * k, y1 = (p.at[1] + p.size[1] / 2) * k
            const z0 = (p.at[2] - p.size[2] / 2) * k, z1 = (p.at[2] + p.size[2] / 2) * k
            const c = light(p.colour || "#ffffff"), sides = p.sides || "trfl"
            const v = (x, y, z) => Qt.vector3d(x, y, z)
            // Whole tiles across a side; none on the narrow end of a wall, where one would only
            // be two lines side by side
            const count = (long, one) => p.tiled && long > 0.3 ? Math.max(1, Math.round(long / one)) : 0
            const span = n => n > 0 ? [0, n] : [0.5, 0.5]
            const u = span(count(p.size[0], tile)), w = span(count(p.size[2], tile)), h = span(count(p.size[1], tile / 2))
            if (sides.includes("t")) face(v(x0, y1, z1), v(x1, y1, z1), v(x1, y1, z0), v(x0, y1, z0), up, c, u[0], w[0], u[1], w[1])
            if (sides.includes("r")) face(v(x1, y0, z1), v(x1, y0, z0), v(x1, y1, z0), v(x1, y1, z1), right, c, w[0], h[0], w[1], h[1])
            if (sides.includes("f")) face(v(x0, y0, z1), v(x1, y0, z1), v(x1, y1, z1), v(x0, y1, z1), front, c, u[0], h[0], u[1], h[1])
            if (sides.includes("l")) face(v(x0, y0, z0), v(x0, y0, z1), v(x0, y1, z1), v(x0, y1, z0), left, c, w[0], h[0], w[1], h[1])
            if (sides.includes("k")) face(v(x1, y0, z0), v(x0, y0, z0), v(x0, y1, z0), v(x1, y1, z0), back, c, u[0], h[0], u[1], h[1])
            if (sides.includes("b")) face(v(x0, y0, z0), v(x1, y0, z0), v(x1, y0, z1), v(x0, y0, z1), down, c, u[0], w[0], u[1], w[1])
        }
        const tube = p => {
            const c = light(p.colour || "#ffffff"), n = 20, r = p.r * k, half = p.long / 2 * k
            // Round the rod: the way out at an angle and a place along it, in the axes of the scene
            const put = p.tube === "x" ? (a, b, l) => Qt.vector3d(l, a, b) : p.tube === "y" ? (a, b, l) => Qt.vector3d(b, l, a) : (a, b, l) => Qt.vector3d(a, b, l)
            const mid = Qt.vector3d(p.at[0] * k, p.at[1] * k, p.at[2] * k), flat = Qt.vector2d(0.5, 0.5)
            const i = at.length
            for (let j = 0; j <= n; j++) {
                const a = 2 * Math.PI * j / n, x = Math.cos(a), y = Math.sin(a)
                for (const e of [-1, 1]) { at.push(mid.plus(put(x * r, y * r, e * half))); normals.push(put(x, y, 0)); uvs.push(flat); colours.push(c) }
                if (j < n) { const q = i + 2 * j; order.push(q, q + 2, q + 3, q, q + 3, q + 1) }
            }
            for (const e of [-1, 1]) {
                const m = at.length, out = put(0, 0, e)
                for (let j = 0; j < n; j++) {
                    const a = 2 * Math.PI * j / n
                    at.push(mid.plus(put(Math.cos(a) * r, Math.sin(a) * r, e * half))); normals.push(out); uvs.push(flat); colours.push(c)
                    if (j > 1) { if (e > 0) order.push(m, m + j - 1, m + j); else order.push(m, m + j, m + j - 1) }
                }
            }
        }
        const ring = p => {
            const c = light(p.colour || "#ffffff"), n = 64, i = at.length, flat = Qt.vector2d(0.5, 0.5)
            for (let j = 0; j <= n; j++) {
                const a = 2 * Math.PI * j / n
                for (const r of [p.r - p.wide, p.r]) { at.push(Qt.vector3d((p.ring[0] + Math.sin(a) * r) * k, p.ring[1] * k, (p.ring[2] + Math.cos(a) * r) * k)); normals.push(up); uvs.push(flat); colours.push(c) }
                if (j < n) { const q = i + 2 * j; order.push(q, q + 1, q + 3, q, q + 3, q + 2) }
            }
        }
        for (const p of parts) {
            if (p.tube) tube(p)
            else if (p.ring) ring(p)
            else if (p.face) {
                const q = p.face.map(a => Qt.vector3d(a[0] * k, a[1] * k, a[2] * k))
                face(q[0], q[1], q[2], q[3], up, light(p.colour || "#ffffff"), p.uv[0], 1 - p.uv[3], p.uv[2], 1 - p.uv[1])
            } else box(p)
        }
        made.positions = at
        made.normals = normals
        made.uv0s = uvs
        made.colors = colours
        made.indexes = order
    }
}
