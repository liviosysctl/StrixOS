// GLaDOS's joints (ApGlados): what turns every joint of her figure from how she hangs just now,
// `hold` once when the figure is there, `pose` with every frame. It is done in plain numbers and
// not with the vectors and quaternions of QML, of which every step makes a new one: at the rate of
// the screen that alone took a quarter of a core and halted the sheet to clear them away again. A
// joint is only turned once it is a hundredth of a degree from where it was last put, which on
// her is less than a tenth of a pixel, so while she merely sways most frames touch nothing.
import QtQuick
import QtQuick3D

QtObject {
    id: joints

    /// The joints of the figure she is moved by
    readonly property var names: ["rotates", "string1", "string2", "string3", "string4", "string5", "centerX", "centerZ", "shoulder", "neckZ", "neckY", "head",
        "bolt", "chainbolt", "ear", "headInner", "headOuter", "eyeTurn", "flapTop", "flapBottom"]
    /// How far a joint has to be from where it was put to be turned again, in degrees
    readonly property real least: 0.01
    /// The figure that is held, as functions over its numbers: { pose, chin }
    property var held: null

    /// Takes the joints of the loaded figure as they hang at rest
    function hold(item) { joints.held = joints.rig(item) }
    function pose(now, extra, all) { return joints.held !== null && joints.held.pose(now, extra, all) }
    /// The lowest point of her head, as [x, y, z] of her scene; the same list every time, or null
    function chin() { return joints.held === null ? null : joints.held.chin() }

    /// An angle held between the two stops of its joint
    function stop(angle, lo, hi) { return angle < lo ? lo : angle > hi ? hi : angle }

    function find(node, name) {
        if (node.objectName === name) return node
        for (const c of node.children) { const f = find(c, name); if (f) return f }
        return null
    }

    function rig(item) {
        const names = joints.names, n = names.length, least = joints.least, stop = joints.stop
        const RAD = Math.PI / 360
        const nodes = names.map(name => item[name] || null)
        // The turn of each joint at rest (x, y, z, w), a copy: what a joint gives is a view on it
        const rest = new Float64Array(n * 4)
        nodes.forEach((node, j) => {
            if (!node) return
            const q = node.rotation
            rest[j * 4] = q.x; rest[j * 4 + 1] = q.y; rest[j * 4 + 2] = q.z; rest[j * 4 + 3] = q.scalar
        })
        // Where the flaps sit in the frame of the eye at rest
        const flapAt = ["flapTop", "flapBottom"].map(name => { const p = item[name] ? item[name].position : Qt.vector3d(0, 0, 0); return [p.x, p.y, p.z] })
        /// The turns each joint has now on top of its rest, in degrees (NaN: not put yet), and as
        /// a quaternion
        const was = new Float64Array(n * 3).fill(NaN)
        const now4 = new Float64Array(rest)
        /// More turns for a joint, by its place: [x, y, z], or undefined
        const more = []
        let moreOf = null

        const index = {}
        names.forEach((name, j) => index[name] = j)
        const CENTER_X = index.centerX, CENTER_Z = index.centerZ, FLAP_TOP = index.flapTop, FLAP_BOTTOM = index.flapBottom
        const ROTATES = index.rotates, STRING1 = index.string1, STRING2 = index.string2, STRING3 = index.string3, STRING4 = index.string4, STRING5 = index.string5
        const SHOULDER = index.shoulder, NECK_Z = index.neckZ, NECK_Y = index.neckY, HEAD = index.head
        const HEAD_INNER = index.headInner, HEAD_OUTER = index.headOuter, EYE = index.eyeTurn

        /// Turns joint j by x, y, z degrees from its rest; says whether it had to move for that
        function turn(j, x, y, z, all) {
            const e = more[j]
            if (e !== undefined) { x += e[0]; y += e[1]; z += e[2] }
            const a = j * 3
            const dx = x - was[a], dy = y - was[a + 1], dz = z - was[a + 2]
            if (!all && dx < least && dx > -least && dy < least && dy > -least && dz < least && dz > -least) return false
            const node = nodes[j]
            if (node === null) return false
            was[a] = x; was[a + 1] = y; was[a + 2] = z
            // The turn as a quaternion (Quaternion.fromEulerAngles), after the rest of the joint
            const cy = Math.cos(y * RAD), sy = Math.sin(y * RAD), cz = Math.cos(z * RAD), sz = Math.sin(z * RAD), cx = Math.cos(x * RAD), sx = Math.sin(x * RAD)
            const ew = cy * cz * cx + sy * sz * sx, ex = cy * cz * sx + sy * sz * cx, ey = sy * cz * cx - cy * sz * sx, ez = cy * sz * cx - sy * cz * sx
            const b = j * 4
            const rx = rest[b], ry = rest[b + 1], rz = rest[b + 2], rw = rest[b + 3]
            const qx = rw * ex + rx * ew + ry * ez - rz * ey
            const qy = rw * ey - rx * ez + ry * ew + rz * ex
            const qz = rw * ez + rx * ey - ry * ex + rz * ew
            const qw = rw * ew - rx * ex - ry * ey - rz * ez
            now4[b] = qx; now4[b + 1] = qy; now4[b + 2] = qz; now4[b + 3] = qw
            node.rotation = Qt.quaternion(qw, qx, qy, qz)
            return true
        }
        /// The two flaps are shells around her eye: they turn about its centre, where the joint of
        /// the eye is. Their own joints sit forty units behind it, in the middle of her head, and
        /// about those they would swing through the eye and through each other
        function carry(j, at) {
            const b = j * 4
            const qx = now4[b], qy = now4[b + 1], qz = now4[b + 2], qw = now4[b + 3], rx = -rest[b], ry = -rest[b + 1], rz = -rest[b + 2], rw = rest[b + 3]
            const x = qw * rx + qx * rw + qy * rz - qz * ry
            const y = qw * ry - qx * rz + qy * rw + qz * rx
            const z = qw * rz + qx * ry - qy * rx + qz * rw
            const w = qw * rw - qx * rx - qy * ry - qz * rz
            const px = at[0], py = at[1], pz = at[2]
            const tx = 2 * (y * pz - z * py), ty = 2 * (z * px - x * pz), tz = 2 * (x * py - y * px)
            nodes[j].position = Qt.vector3d(px + w * tx + y * tz - z * ty, py + w * ty + z * tx - x * tz, pz + w * tz + x * ty - y * tx)
        }

        const arms = joints.arms(item)

        /// Every joint to where she hangs `now` (ApGlados.now); `all` turns each of them anew
        function pose(now, extra, all) {
            if (extra !== moreOf) {
                moreOf = extra
                for (let j = 0; j < n; j++) more[j] = extra[names[j]]
            }
            const bodyX = now.bodyX, headX = now.headX, sway = now.sway, askew = now.askew, nod = now.nod, loud = now.loud
            const upB = 1 - stop(now.bodyY, 0, 1), upH = 1 - stop(now.headY, 0, 1)
            let moved = turn(ROTATES, 0, 34 * bodyX, 0, all)
            moved = turn(STRING1, 0, 0, 7 * (bodyX - headX) + 1.2 * sway, all) || moved
            moved = turn(STRING2, 0, 3.6 * now.rear, 0, all) || moved
            moved = turn(STRING3, 0, 5 * upB + 0.8 * sway, 0, all) || moved
            moved = turn(STRING4, 9 * now.twist, 0, 0, all) || moved
            moved = turn(STRING5, 0, 6.5 * now.lean, 0, all) || moved
            // Her own moves: the face to who sits there, the eye, its two flaps, the disc that
            // carries the eye, the shell around it, and the links of her body. Each part of her
            // head turns about its true hinge and stops where it would touch another part (the
            // stops were measured on the model; the workbench LabGView of the rig in ApertureAssets
            // shows them); a spring that overshoots meets the stop, as a motor does.
            // The arms hold the body and bend with it (reach); the further it turns, the more they
            // have to bend, so it turns no more than twelve degrees
            const bentX = turn(CENTER_X, 20 * upB, 0, 9 * askew, all)
            const bentZ = turn(CENTER_Z, 0, 0, 12 * (now.face > now.facing ? now.face : now.facing), all)
            if (bentX || bentZ) { moved = true; reach(all) }
            moved = turn(SHOULDER, 26 * upH - 10 * nod, 0, 0, all) || moved
            moved = turn(NECK_Z, 14 * (headX - bodyX), 0, 0, all) || moved
            moved = turn(NECK_Y, 0, 12 * upH - 12 * nod, 0, all) || moved
            moved = turn(HEAD, 0, 0, 10 * askew + 1.5 * sway + 14 * now.tilt, all) || moved
            // The eye turns in the disc: up and down freely, to the sides until it meets the edge
            // of the slot in the shell
            moved = turn(EYE, stop(7 + 23 * now.eyeUp - 3 * loud, 0, 30), 0, stop(11 * now.eyeSide, -8.5, 9.5), all) || moved
            // The flaps are two shells around the eye that touch each other at rest: shut, the top
            // one comes down three degrees and the bottom one up one and a half, until their edges
            // meet; open, the top one goes back nine degrees and the bottom one two, until the
            // housing stops them
            const top = now.lidTop, bottom = now.lidBottom
            const shutTop = top >= 0 ? 3 * (top < 1 ? top : 1) : 9 * (top > -1 ? top : -1)
            const shutBottom = bottom >= 0 ? 1.5 * (bottom < 1 ? bottom : 1) : 2 * (bottom > -1 ? bottom : -1)
            if (turn(FLAP_TOP, stop(shutTop - 1.5 * loud, -10, 3), 0, 0, all)) { moved = true; carry(FLAP_TOP, flapAt[0]) }
            if (turn(FLAP_BOTTOM, -stop(shutBottom - 0.6 * loud, -2.2, 1.5), 0, 0, all)) { moved = true; carry(FLAP_BOTTOM, flapAt[1]) }
            // The shell sits tight on her head and only gives a degree; the disc turns in the shell
            // until the eye meets the edge of the slot in it
            const outer = stop(now.shell, -0.7, 1)
            moved = turn(HEAD_OUTER, outer, 0, 0, all) || moved
            moved = turn(HEAD_INNER, outer + stop(4 * now.inner - 1.5 * loud, -2.4, 3.4), 0, 0, all) || moved
            // What nothing of hers turns, a workbench may
            if (all) for (let j = 12; j < 15; j++) turn(j, 0, 0, 0, all)
            return moved
        }

        // How the middle of her body sits on the link both arms hang from as well: it alone says
        // how they have to bend
        const cx = nodes[CENTER_X] ? nodes[CENTER_X].position : Qt.vector3d(0, 0, 0), cz = nodes[CENTER_Z] ? nodes[CENTER_Z].position : Qt.vector3d(0, 0, 0)
        const xAt = [cx.x, cx.y, cx.z], zAt = [cz.x, cz.y, cz.z]
        function reach(all) {
            if (arms.length === 0) return
            const a = CENTER_X * 4, b = CENTER_Z * 4
            const ax = now4[a], ay = now4[a + 1], az = now4[a + 2], aw = now4[a + 3], bx = now4[b], by = now4[b + 1], bz = now4[b + 2], bw = now4[b + 3]
            const px = zAt[0], py = zAt[1], pz = zAt[2]
            const tx = 2 * (ay * pz - az * py), ty = 2 * (az * px - ax * pz), tz = 2 * (ax * py - ay * px)
            const atX = xAt[0] + px + aw * tx + ay * tz - az * ty, atY = xAt[1] + py + aw * ty + az * tx - ax * tz, atZ = xAt[2] + pz + aw * tz + ax * ty - ay * tx
            const qx = aw * bx + ax * bw + ay * bz - az * by, qy = aw * by - ax * bz + ay * bw + az * bx, qz = aw * bz + ax * by - ay * bx + az * bw, qw = aw * bw - ax * bx - ay * by - az * bz
            for (let i = 0; i < arms.length; i++) arms[i](atX, atY, atZ, qx, qy, qz, qw, all)
        }

        // Her head is as good as an ellipsoid, 75 by 74 by 96 units (fitted to the lower end of
        // the mesh over 600 poses: within two pixels on the sheet as a rule, seven at most). Its
        // lowest point runs smoothly over it as she turns
        const head = nodes[HEAD], lowest = [0, 0, 0]
        function chin() {
            if (head === null) return null
            const q = head.sceneRotation, x = q.x, y = q.y, z = q.z, w = q.scalar
            // Down, as her head sees it, and from its middle to its rim in that direction
            const dx = -2 * (x * y + w * z), dy = 2 * (x * x + z * z) - 1, dz = -2 * (y * z - w * x)
            const long = 1 / Math.sqrt(1407 * dx * dx + 1373 * dy * dy + 2310 * dz * dz)
            const p = head.mapPositionToScene(Qt.vector3d(-4.35 + 1407 * dx * long, 1.38 + 1373 * dy * long, 12.86 + 2310 * dz * long))
            lowest[0] = p.x; lowest[1] = p.y; lowest[2] = p.z
            return lowest
        }

        return { pose: pose, chin: chin }
    }

    // Her two arms hang from the top of her body and hold it at its middle. In the model each is
    // a chain of links that a solver keeps on its holder; Qt Quick 3D solves nothing, so without
    // this the arms would stay where they hang while the body turns into them. Whenever the body
    // has turned, the links start from their rest and, from the top down, each turns a share of
    // what brings the hand to where the body holds it now, over and over: so the whole arm bends
    // a little rather than its last link a lot. The hand keeps the hold it has at rest.
    // Each arm is a function of where the body is and how it is turned, in the frame of the link
    // the arms and the body hang from (main_string_05): how that link itself hangs changes nothing
    // in how the arms bend
    function arms(item) {
        const chains = [["arm02_01", "arm02_02", "arm02_03", "arm02_04", "arm02_05", "arm02_06", "arm02_ik"],
            ["arm_01_01", "arm_01_03", "arm_01_05", "arm_01_07", "arm_01_09", "arm_01_11", "arm_01_ik"]]
        const body = item.centerZ
        const out = []
        for (const names of chains) {
            const nodes = names.map(name => find(item, name))
            if (!body || nodes.some(node => !node)) continue
            out.push(joints.arm(nodes.slice(0, 6), nodes[6], body))
        }
        return out
    }
    function arm(links, holder, body) {
        const least = joints.least * Math.PI / 360
        const hand = links[5]
        // At rest, in the frame of the link they hang from: where each link is and how it is
        // turned, the last one being the hand
        const top = links[0].parent
        const restP = new Float64Array(18), restG = new Float64Array(24)
        const inTop = top.sceneRotation.inverted()
        links.forEach((node, i) => {
            const p = top.mapPositionFromScene(node.scenePosition), q = inTop.times(node.sceneRotation)
            restP[i * 3] = p.x; restP[i * 3 + 1] = p.y; restP[i * 3 + 2] = p.z
            restG[i * 4] = q.x; restG[i * 4 + 1] = q.y; restG[i * 4 + 2] = q.z; restG[i * 4 + 3] = q.scalar
        })
        // Where the holder is in the hand and in the body, and how the hand sits in the body
        const grip = hand.mapPositionFromScene(holder.scenePosition), goal = body.mapPositionFromScene(holder.scenePosition)
        const holdQ = body.sceneRotation.inverted().times(hand.sceneRotation)
        const gx = grip.x, gy = grip.y, gz = grip.z, ox = goal.x, oy = goal.y, oz = goal.z, hx = holdQ.x, hy = holdQ.y, hz = holdQ.z, hw = holdQ.scalar
        const P = new Float64Array(18), G = new Float64Array(24)
        /// The turn each link was given last
        const given = new Float64Array(24).fill(NaN)

        return function(bx, by, bz, qx, qy, qz, qw, all) {
            P.set(restP); G.set(restG)
            // Where the hand has to take hold
            let tx = 2 * (qy * oz - qz * oy), ty = 2 * (qz * ox - qx * oz), tz = 2 * (qx * oy - qy * ox)
            const X = bx + ox + qw * tx + qy * tz - qz * ty, Y = by + oy + qw * ty + qz * tx - qx * tz, Z = bz + oz + qw * tz + qx * ty - qy * tx
            // How the hand is turned, and from its joint to where it takes hold
            const kx = qw * hx + qx * hw + qy * hz - qz * hy, ky = qw * hy - qx * hz + qy * hw + qz * hx, kz = qw * hz + qx * hy - qy * hx + qz * hw, kw = qw * hw - qx * hx - qy * hy - qz * hz
            tx = 2 * (ky * gz - kz * gy); ty = 2 * (kz * gx - kx * gz); tz = 2 * (kx * gy - ky * gx)
            const vx = gx + kw * tx + ky * tz - kz * ty, vy = gy + kw * ty + kz * tx - kx * tz, vz = gz + kw * tz + kx * ty - ky * tx
            // How all that the links have turned so far in a pass turns what hangs on them
            let cx = 0, cy = 0, cz = 0, cw = 1
            for (let pass = 0; pass < 10; pass++) {
                cx = 0; cy = 0; cz = 0; cw = 1
                let ex = P[15] + vx, ey = P[16] + vy, ez = P[17] + vz
                const far = (ex - X) * (ex - X) + (ey - Y) * (ey - Y) + (ez - Z) * (ez - Z)
                if (far < 2.5e-5) break
                // Where the joint of the link lies before the links above it have turned, and after
                let ax = P[0], ay = P[1], az = P[2], nx = ax, ny = ay, nz = az
                for (let i = 0; i < 5; i++) {
                    const e1 = ex - nx, e2 = ey - ny, e3 = ez - nz, t1 = X - nx, t2 = Y - ny, t3 = Z - nz
                    const s1 = e2 * t3 - e3 * t2, s2 = e3 * t1 - e1 * t3, s3 = e1 * t2 - e2 * t1
                    const ss = s1 * s1 + s2 * s2 + s3 * s3, dot = e1 * t1 + e2 * t2 + e3 * t3
                    if (ss > 1e-18) {
                        // 0.45 of the angle between the two, as half an angle: sine over the length
                        // of the axis, and cosine (small angles by their series)
                        const slope = ss / (dot * dot)
                        let sine, cosine
                        if (dot > 0 && slope < 0.02) {
                            const k = 0.225 * (1 - slope / 3 + slope * slope / 5) / dot, hh = k * k * ss
                            sine = k * (1 - hh / 6 + hh * hh / 120); cosine = 1 - hh / 2 + hh * hh / 24
                        } else {
                            const s = Math.sqrt(ss), half = 0.225 * Math.atan2(s, dot)
                            sine = Math.sin(half) / s; cosine = Math.cos(half)
                        }
                        const rx = s1 * sine, ry = s2 * sine, rz = s3 * sine
                        // The hand swings about this joint
                        const u1 = 2 * (ry * e3 - rz * e2), u2 = 2 * (rz * e1 - rx * e3), u3 = 2 * (rx * e2 - ry * e1)
                        ex = nx + e1 + cosine * u1 + ry * u3 - rz * u2; ey = ny + e2 + cosine * u2 + rz * u1 - rx * u3; ez = nz + e3 + cosine * u3 + rx * u2 - ry * u1
                        // and with it all that hangs on this link
                        const w1 = cosine * cx + rx * cw + ry * cz - rz * cy, w2 = cosine * cy - rx * cz + ry * cw + rz * cx, w3 = cosine * cz + rx * cy - ry * cx + rz * cw
                        cw = cosine * cw - rx * cx - ry * cy - rz * cz
                        cx = w1; cy = w2; cz = w3
                    }
                    const a = i * 4
                    const g1 = G[a], g2 = G[a + 1], g3 = G[a + 2], g4 = G[a + 3]
                    G[a] = cw * g1 + cx * g4 + cy * g3 - cz * g2; G[a + 1] = cw * g2 - cx * g3 + cy * g4 + cz * g1
                    G[a + 2] = cw * g3 + cx * g2 - cy * g1 + cz * g4; G[a + 3] = cw * g4 - cx * g1 - cy * g2 - cz * g3
                    // The next joint, from this one
                    const b = i * 3 + 3
                    const d1 = P[b] - ax, d2 = P[b + 1] - ay, d3 = P[b + 2] - az
                    ax = P[b]; ay = P[b + 1]; az = P[b + 2]
                    const l1 = 2 * (cy * d3 - cz * d2), l2 = 2 * (cz * d1 - cx * d3), l3 = 2 * (cx * d2 - cy * d1)
                    nx += d1 + cw * l1 + cy * l3 - cz * l2; ny += d2 + cw * l2 + cz * l1 - cx * l3; nz += d3 + cw * l3 + cx * l2 - cy * l1
                    P[b] = nx; P[b + 1] = ny; P[b + 2] = nz
                }
            }
            G[20] = cw * kx + cx * kw + cy * kz - cz * ky; G[21] = cw * ky - cx * kz + cy * kw + cz * kx
            G[22] = cw * kz + cx * ky - cy * kx + cz * kw; G[23] = cw * kw - cx * kx - cy * ky - cz * kz
            // Each link from the one above it
            let px = 0, py = 0, pz = 0, pw = 1
            for (let a = 0; a < 24; a += 4) {
                const g1 = G[a], g2 = G[a + 1], g3 = G[a + 2], g4 = G[a + 3]
                const x = pw * g1 - px * g4 - py * g3 + pz * g2, y = pw * g2 + px * g3 - py * g4 - pz * g1, z = pw * g3 - px * g2 + py * g1 - pz * g4, w = pw * g4 + px * g1 + py * g2 + pz * g3
                px = g1; py = g2; pz = g3; pw = g4
                if (all || !(Math.abs(x - given[a]) < least && Math.abs(y - given[a + 1]) < least && Math.abs(z - given[a + 2]) < least && Math.abs(w - given[a + 3]) < least)) {
                    given[a] = x; given[a + 1] = y; given[a + 2] = z; given[a + 3] = w
                    links[a / 4].rotation = Qt.quaternion(w, x, y, z)
                }
            }
        }
    }
}
