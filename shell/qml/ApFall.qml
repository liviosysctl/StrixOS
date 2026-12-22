// How a thing goes over the end of the conveyor (ApBelt3D) and down into the hatch: worked out
// once as a rigid body and then only played.
import QtQml

QtObject {
    id: physics

    /// The conveyor: how fast it runs, the height of its belt, the radius of its rollers, its
    /// length, and the shaft past its end along it (a0, a1) and half its width across
    required property var conveyor
    /// What one unit of the turret's figure is in sides of a machine, the side of a crate, and
    /// how deep the shaft is
    property real unit: 0.0113
    property real crate: 0.38
    property real deep: 0.45

    // How the turret goes over the end, worked out once: a rigid body in the plane along
    // the belt, its outline as the figure stands seen from the side (forward is +x, in
    // units of the figure from between its feet), carried by the belt and the roller with
    // friction, tipping as its weight passes the roller, falling under gravity into the
    // shaft and bumping its walls. The path is in 1/120 s from when its front feet reach
    // the end, x from the end of the belt; `hidden` is when the rims of the shaft hide all
    // of it, or its bottom: then it is gone. It is worked out a little in every frame,
    // while the turret rides: what this returns takes a number of steps and gives the
    // result once there is one.
    function turretBody() {
        const out = [[24.8, 0.1], [20.4, 6.8], [17.1, 15.8], [14.0, 18.6], [12.5, 19.4], [7.2, 16.9], [2.5, 17.9], [-1.0, 22.6],
            [-8.5, 24.6], [-12.0, 31.9], [-16.1, 27.0], [-20.4, 6.2], [-21.9, 1.0], [-22.9, 0.8], [-22.4, 8.8], [-17.9, 27.2],
            [-19.6, 28.5], [-18.1, 31.0], [-12.8, 34.1], [-7.2, 34.6], [-4.6, 35.8], [-4.1, 43.5], [-2.6, 50.0], [2.4, 57.5],
            [2.5, 68.6], [2.9, 57.8], [6.2, 58.4], [10.6, 55.2], [14.9, 43.0], [14.9, 30.8], [13.4, 24.2], [11.1, 21.8],
            [17.2, 21.1], [20.6, 19.0], [21.1, 17.8], [19.1, 16.5]]
        // Its weight sits in its shell, which turns like an ellipse of these half axes
        const u = physics.unit
        return { out: out.map(q => [q[0] * u, q[1] * u]), cx: 5 * u, cy: 36 * u, inertia: (10.5 * 10.5 + 21 * 21) / 4 * u * u,
            front: 24.8 * u, wide: 14.2 * u }
    }
    function crateBody() {
        const h = crate / 2
        return { out: [[-h, 0], [h, 0], [h, crate], [-h, crate]], cx: 0, cy: h, inertia: crate * crate / 6, front: h, wide: h }
    }
    function fall(body) {
        const cx = body.cx, cy = body.cy, inertia = body.inertia, out = body.out
        const pts = []
        for (let i = 0; i < out.length; i++) {
            const a = out[i], b = out[(i + 1) % out.length]
            const n = Math.max(1, Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 0.03))
            for (let k = 0; k < n; k++)
                pts.push([a[0] + (b[0] - a[0]) * k / n - cx, a[1] + (b[1] - a[1]) * k / n - cy])
        }
        // Gravity in sides of a machine (a person is about 1.3 of them), the belt, the shaft
        const g = 7, v = conveyor.speed, top = conveyor.top, r = conveyor.roller
        const h0 = conveyor.a0 - conveyor.len, h1 = conveyor.a1 - conveyor.len, floor = -0.03, bottom = floor - physics.deep + 0.01
        const kN = 6000, cN = 40, mu = 0.8, dt = 2e-4
        // How far it reaches to either side, for what the rims hide
        const wide = body.wide
        let X = -0.02 - body.front + cx, Y = top + cy, VX = v, VY = 0, A = 0, W = 0
        const path = []
        let t = 0, next = 0, done = false
        return function (steps) {
            for (let i = 0; i < steps && !done; i++) {
                if (t >= next - 1e-9) {
                    const c = Math.cos(A), s = Math.sin(A)
                    path.push([X - cx * c + cy * s, Y - cx * s - cy * c, A])
                    next += 1 / 120
                    // Out of sight: every point below the bottom, or behind a near rim
                    let seen = false
                    for (const q of pts) {
                        const x = X + q[0] * c - q[1] * s, y = Y + q[0] * s + q[1] * c, up = floor - y
                        if (y >= bottom && (y >= floor || (x + up < h1 && up < conveyor.half + wide))) { seen = true; break }
                    }
                    if (!seen || t > 3) { done = true; break }
                }
                let FX = 0, FY = -g, TQ = 0
                const c = Math.cos(A), s = Math.sin(A)
                for (const q of pts) {
                    const rx = q[0] * c - q[1] * s, ry = q[0] * s + q[1] * c, px = X + rx, py = Y + ry
                    // How deep the point is in what it touches, the way out, and how that moves
                    let d = 0, nx = 0, ny = 0, sx = 0, sy = 0
                    if (px <= 0 && py <= top && py >= 0) { d = top - py; ny = 1; sx = v }
                    const ox = px, oy = py - r, dist = Math.hypot(ox, oy)
                    if (dist < r && r - dist > d) { d = r - dist; nx = ox / dist; ny = oy / dist; sx = v * ny; sy = -v * nx }
                    if (py <= floor && (px <= h0 || px >= h1)) {
                        const up = floor - py, side = px <= h0 ? h0 - px : px - h1
                        if (Math.min(up, side) > d) {
                            d = Math.min(up, side); sx = sy = 0
                            nx = up < side ? 0 : (px <= h0 ? 1 : -1); ny = up < side ? 1 : 0
                        }
                    }
                    if (d <= 0) continue
                    const vx = VX - W * ry - sx, vy = VY + W * rx - sy, vn = vx * nx + vy * ny
                    const fn = Math.max(0, kN * d - cN * vn)
                    const tx = vx - vn * nx, ty = vy - vn * ny, tv = Math.hypot(tx, ty)
                    const ft = tv > 1e-9 ? -mu * fn * Math.min(1, tv / 0.02) / tv : 0
                    const fx = fn * nx + ft * tx, fy = fn * ny + ft * ty
                    FX += fx; FY += fy; TQ += rx * fy - ry * fx
                }
                VX += FX * dt; VY += FY * dt; W += TQ / inertia * dt
                X += VX * dt; Y += VY * dt; A += W * dt
                t += dt
            }
            return done ? { path: path, hidden: (path.length - 1) / 120 } : null
        }
    }
}
