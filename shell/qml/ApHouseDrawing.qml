// The building of ApScene drawn in lines: what a machine without Qt Quick 3D shows, and the
// ghost of the picture in three dimensions while that is still coming, in the same place and
// of the same shape.
import QtQuick

Canvas {
    id: canvas

    required property var scene
    /// The machine under the pointer, by its name
    property string pointed: ""

    Connections {
        target: canvas.scene
        function onPlanChanged() { canvas.requestPaint() }
        function onThemeChanged() { canvas.requestPaint() }
        // The ghost is gone before a reading changes; without the picture in three dimensions
        // the drawing shows them
        function onBoxesChanged() { if (canvas.scene.flat) canvas.requestPaint() }
    }
    onPointedChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        const scene = canvas.scene, fall = scene.fall
        const p = scene.plan, k = p.k
        if (p.rooms.length === 0) return
        const P = (u, v, z) => scene.at(u, v, z)
        const quad = (pts, fill, stroke, width) => {
            ctx.beginPath()
            ctx.moveTo(pts[0].x, pts[0].y)
            for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y)
            ctx.closePath()
            if (fill) { ctx.fillStyle = fill; ctx.fill() }
            if (stroke) { ctx.strokeStyle = stroke; ctx.lineWidth = width || 1; ctx.stroke() }
        }
        const line = (a, b, stroke, width) => { ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.strokeStyle = stroke; ctx.lineWidth = width || 1; ctx.stroke() }
        const dark = "#585c5f", darker = "#45494c", tile = "rgba(0,0,0,0.13)", ink = "#1b1e21"
        ctx.lineJoin = "round"

        // The base: its top in the colour of the slide, its sides dark
        const U = p.maxU, V = p.maxV, m = -0.6
        quad([P(m, V, 0), P(U, V, 0), P(U, V, -scene.baseH), P(m, V, -scene.baseH)], dark)
        quad([P(U, m, 0), P(U, V, 0), P(U, V, -scene.baseH), P(U, m, -scene.baseH)], darker)
        quad([P(m, m, 0), P(U, m, 0), P(U, V, 0), P(m, V, 0)], "#c9ccd3", darker, 1)

        // The people of the slides: black, a round head over a body that widens to the feet
        const person = (u, v, h) => {
            const f = P(u, v, 0), s = h * k
            ctx.fillStyle = ink
            ctx.beginPath(); ctx.arc(f.x, f.y - s * 0.82, s * 0.17, 0, 2 * Math.PI); ctx.fill()
            ctx.beginPath()
            ctx.moveTo(f.x - s * 0.13, f.y - s * 0.62); ctx.lineTo(f.x + s * 0.13, f.y - s * 0.62)
            ctx.lineTo(f.x + s * 0.2, f.y - s * 0.3); ctx.lineTo(f.x + s * 0.12, f.y - s * 0.3); ctx.lineTo(f.x + s * 0.12, f.y)
            ctx.lineTo(f.x + s * 0.02, f.y); ctx.lineTo(f.x, f.y - s * 0.26); ctx.lineTo(f.x - s * 0.02, f.y)
            ctx.lineTo(f.x - s * 0.12, f.y); ctx.lineTo(f.x - s * 0.12, f.y - s * 0.3); ctx.lineTo(f.x - s * 0.2, f.y - s * 0.3)
            ctx.closePath(); ctx.fill()
        }

        p.rooms.forEach((r, room) => {
            const u0 = r.u, u1 = r.u + r.w, v0 = r.v, v1 = r.v + scene.deep, H = scene.wallH
            // Between two rooms the wall is cut away in front, before the last machine of the one
            // before; the test chamber's keeps its height, for its door
            const first = !p.rooms.some(o => o.row === r.row && o.u < r.u)
            const cut = first || r.chamber ? v1 : v0 + scene.cutAt, low = first || r.chamber ? H : scene.cutH
            // The floor and its tiles
            quad([P(u0, v0, 0), P(u1, v0, 0), P(u1, v1, 0), P(u0, v1, 0)], "#ffffff", darker, 1)
            for (let u = u0 + 0.85; u < u1 - 0.1; u += 0.85) line(P(u, v0, 0), P(u, v1, 0), tile)
            for (let v = v0 + 0.85; v < v1 - 0.1; v += 0.85) line(P(u0, v, 0), P(u1, v, 0), tile)
            // The two walls behind, tiled, with their dark tops
            quad([P(u0, v0, 0), P(u1, v0, 0), P(u1, v0, H), P(u0, v0, H)], "#f7f8f8", darker, 1)
            quad([P(u0, v0, 0), P(u0, v1, 0), P(u0, v1, low), P(u0, cut, low), P(u0, cut, H), P(u0, v0, H)], "#e6e9ea", darker, 1)
            for (let z = 0.425; z < H - 0.1; z += 0.425) { line(P(u0, v0, z), P(u1, v0, z), tile); line(P(u0, v0, z), P(u0, z > low - 0.1 ? cut : v1, z), tile) }
            for (let u = u0 + 0.85; u < u1 - 0.1; u += 0.85) line(P(u, v0, 0), P(u, v0, H), tile)
            for (let v = v0 + 0.8; v < v1 - 0.1; v += 0.8) line(P(u0, v, 0), P(u0, v, v > cut ? low : H), tile)
            const t = 0.16
            quad([P(u0 - t, v0 - t, H), P(u1, v0 - t, H), P(u1, v0, H), P(u0, v0, H)], dark, darker, 1)
            quad([P(u0 - t, v0 - t, H), P(u0, v0, H), P(u0, cut, H), P(u0 - t, cut, H)], dark, darker, 1)
            quad([P(u1, v0 - t, H), P(u1, v0, H), P(u1, v0, 0), P(u1, v0 - t, 0)], darker)
            if (cut < v1) {
                quad([P(u0 - t, cut, H), P(u0, cut, H), P(u0, cut, low), P(u0 - t, cut, low)], dark)
                quad([P(u0 - t, cut, low), P(u0, cut, low), P(u0, v1, low), P(u0 - t, v1, low)], dark, darker, 1)
            }
            quad([P(u0 - t, v1, low), P(u0, v1, low), P(u0, v1, 0), P(u0 - t, v1, 0)], dark)
            // The name of the room on the tiles of its wall
            ctx.save()
            const n = P(u0 + 0.2, v0, r.chamber ? 1.4 : 0.97)
            ctx.transform(fall.ux, fall.uy, 0, fall.zy, n.x, n.y)
            ctx.fillStyle = "#33363d"
            ctx.font = "italic bold " + Math.max(8, Math.round(k * 0.4)) + "px '" + ApStyle.sans + "'"
            ctx.textAlign = "left"
            ctx.fillText(r.net, 0, 0)
            ctx.restore()

            // The machines
            for (const b of scene.boxes.filter(o => o.room === room)) {
                const a = b.asset, u = b.u, v = b.v
                const st = b.state, hot = canvas.pointed === b.name
                const load = Math.min(1, ((a.monitoring && a.monitoring.cpu) || 0) / 100)
                const A = P(u, v, 1), B = P(u + 1, v, 1), C = P(u + 1, v + 1, 1), D = P(u, v + 1, 1)
                const C0 = P(u + 1, v + 1, 0), D0 = P(u, v + 1, 0), B0 = P(u + 1, v, 0)
                if (st === "planned") {
                    ctx.setLineDash([3, 3])
                    quad([A, B, C, D], null, dark, 1); quad([D, C, C0, D0], null, dark, 1); quad([C, B, B0, C0], null, dark, 1)
                    ctx.setLineDash([])
                } else {
                    const edge = st === "down" ? "#d9620a" : darker
                    quad([D, C, C0, D0], st === "down" ? "#ffd9b8" : st === "up" ? "#f3f4f5" : "#dfe2e4", edge, 1)
                    quad([C, B, B0, C0], st === "down" ? "#ffc594" : st === "up" ? "#dcdfe1" : "#cfd3d5", edge, 1)
                    if (st === "up" && load > 0.02) {
                        const C1 = P(u + 1, v + 1, load), B1 = P(u + 1, v, load)
                        quad([C1, B1, B0, C0], load > 0.85 ? "#ff9a4d" : Qt.tint("#ffffff", Qt.rgba(scene.theme.r, scene.theme.g, scene.theme.b, 0.75)))
                        quad([C, B, B0, C0], null, edge, 1)
                    }
                    quad([A, B, C, D], st === "down" ? "#ffe9d6" : hot ? "#eef1f2" : "#ffffff", edge, 1)
                }
                // Its name on its face, along the edge
                const parts = b.short.split("-")
                ctx.save()
                ctx.transform(fall.ux, fall.uy, 0, fall.zy, D.x, D.y)
                ctx.fillStyle = st === "down" ? "#a34400" : st === "up" ? ink : "rgba(0,0,0,0.45)"
                ctx.textAlign = "center"
                ctx.font = "italic bold " + Math.max(7, Math.round(k * 0.3)) + "px '" + ApStyle.sans + "'"
                ctx.fillText(parts[0] || "", k * 0.5, k * 0.46)
                ctx.font = "italic " + Math.max(6, Math.round(k * 0.26)) + "px '" + ApStyle.sans + "'"
                ctx.fillText(parts.slice(1).join("-"), k * 0.5, k * 0.78)
                ctx.restore()
            }
        })
        // The conveyor before the house, where it will be
        if (scene.belt > 0) {
            const b0 = V - scene.belt / 2 - 0.4, b1 = b0 + 0.6
            quad([P(0.1, b0, 0.29), P(U - 1.25, b0, 0.29), P(U - 1.25, b1, 0.29), P(0.1, b1, 0.29)], darker)
            quad([P(0.1, b1, 0.29), P(U - 1.25, b1, 0.29), P(U - 1.25, b1, 0), P(0.1, b1, 0)], dark)
        }
        // Somebody is always about
        person(scene.belt > 0 ? 2 : 0.5, V - scene.belt - 0.3, 1.1)
        person(U - 1.1, (scene.deep + scene.street * 0.5), 1.1)
    }
}
