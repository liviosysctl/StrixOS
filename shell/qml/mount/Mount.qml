// The hanger of a core (ApCore3D.qml). Made by shell/figures/mount.sh from mount.py: change it there.
import QtQuick
import QtQuick3D

Node {
    id: root
    objectName: "Root"
    property alias cord: cord
    property alias cradle: cradle
    property alias fork: fork
    property alias swivel: swivel
    property alias sleeve: sleeve
    property alias head: head

    // Resources
    PrincipledMaterial {
        id: steel_material
        objectName: "steel"
        baseColor: "#ff737477"
        metalness: 0.6000000238418579
        roughness: 0.5
        cullMode: PrincipledMaterial.NoCulling
        alphaMode: PrincipledMaterial.Opaque
    }
    PrincipledMaterial {
        id: dark_material
        objectName: "dark"
        baseColor: "#ff3c3d40"
        metalness: 0.6499999761581421
        roughness: 0.44999998807907104
        cullMode: PrincipledMaterial.NoCulling
        alphaMode: PrincipledMaterial.Opaque
    }
    PrincipledMaterial {
        id: chrome_material
        objectName: "chrome"
        baseColor: "#ffdcdfe2"
        metalness: 1
        roughness: 0.1599999964237213
        cullMode: PrincipledMaterial.NoCulling
        alphaMode: PrincipledMaterial.Opaque
    }
    PrincipledMaterial {
        id: pale_material
        objectName: "pale"
        baseColor: "#ffcbcdce"
        roughness: 0.44999998807907104
        cullMode: PrincipledMaterial.NoCulling
        alphaMode: PrincipledMaterial.Opaque
    }
    PrincipledMaterial {
        id: rubber_material
        objectName: "rubber"
        baseColor: "#ff1f1f22"
        roughness: 0.800000011920929
        cullMode: PrincipledMaterial.NoCulling
        alphaMode: PrincipledMaterial.Opaque
    }

    // Nodes:
    Model {
        id: head
        objectName: "head"
        source: "meshes/head_mesh.mesh"
        materials: [
            steel_material,
            dark_material,
            chrome_material
        ]
        Model {
            id: sleeve
            objectName: "sleeve"
            source: "meshes/sleeve_mesh.mesh"
            materials: [
                steel_material,
                dark_material
            ]
        }
        Model {
            id: swivel
            objectName: "swivel"
            source: "meshes/swivel_mesh.mesh"
            materials: [
                steel_material,
                dark_material,
                pale_material,
                chrome_material
            ]
            Node {
                id: fork
                objectName: "fork"
                Node {
                    id: cord
                    objectName: "cord"
                    position: Qt.vector3d(-25, 0, 0)
                }
                Node {
                    id: cradle
                    objectName: "cradle"
                    Model {
                        id: socket
                        objectName: "socket"
                        source: "meshes/socket_mesh.mesh"
                        materials: [
                            steel_material,
                            dark_material
                        ]
                    }
                }
            }
            Model {
                id: lowerArm
                objectName: "lowerArm"
                position: Qt.vector3d(-31.7088, 25.1196, 0)
                source: "meshes/lowerArm_mesh.mesh"
                materials: [
                    steel_material,
                    dark_material,
                    pale_material,
                    chrome_material,
                    rubber_material
                ]
            }
            Model {
                id: strand
                objectName: "strand"
                source: "meshes/strand_mesh.mesh"
                materials: [
                    rubber_material
                ]
            }
            Model {
                id: upperArm
                objectName: "upperArm"
                position: Qt.vector3d(-6, 29, 0)
                source: "meshes/upperArm_mesh.mesh"
                materials: [
                    steel_material,
                    dark_material,
                    pale_material,
                    rubber_material
                ]
            }
        }
    }

    // Animations:
    // The arm follows the ball in the socket on the back of the core. All of it is worked out in
    // one go and in plain numbers whenever the core has leaned or nodded: as properties bound to
    // each other every step of it was worked out again for each of the ones before, up to nine
    // milliseconds for one nod
    Component.onCompleted: { strand.visible = false; upperArm.position = Qt.vector3d(-6, 29, 0); root.bend() }
    Connections { target: fork; function onEulerRotationChanged() { root.bend() } }
    Connections { target: cradle; function onEulerRotationChanged() { root.bend() } }
    function bend() {
        // The shoulder and the length of a link
        const sx = -6, sy = 29, sz = 0, reach = 26
        const r = fork.eulerRotation.x * Math.PI / 180, p = cradle.eulerRotation.z * Math.PI / 180
        // The ball, and the way from the shoulder to it
        const px = -25 * Math.cos(p), py = -25 * Math.sin(p) * Math.cos(r), pz = -25 * Math.sin(p) * Math.sin(r)
        let ax = px - sx, ay = py - sy, az = pz - sz
        const far = Math.hypot(ax, ay, az)
        ax /= far; ay /= far; az /= far
        // The elbow lies off that way, up and to the back
        const along = -0.8 * ax + 0.6 * ay
        let bx = -0.8 - ax * along, by = 0.6 - ay * along, bz = -az * along
        const b = Math.hypot(bx, by, bz)
        bx /= b; by /= b; bz /= b
        const half = far / 2, off = Math.sqrt(Math.max(0, reach * reach - half * half))
        const ex = sx + ax * half + bx * off, ey = sy + ay * half + by * off, ez = sz + az * half + bz * off
        // The pins of the joints lie across both
        let hx = ay * bz - az * by, hy = az * bx - ax * bz, hz = ax * by - ay * bx
        const h = Math.hypot(hx, hy, hz)
        hx /= h; hy /= h; hz /= h
        // The two links, and the ways along them
        const ux = (ex - sx) / reach, uy = (ey - sy) / reach, uz = (ez - sz) / reach
        let lx = px - ex, ly = py - ey, lz = pz - ez
        const l = Math.hypot(lx, ly, lz)
        lx /= l; ly /= l; lz /= l
        upperArm.rotation = root.turn(ux, uy, uz, hx, hy, hz)
        lowerArm.position = Qt.vector3d(ex, ey, ez)
        lowerArm.rotation = root.turn(lx, ly, lz, hx, hy, hz)
        // The cable runs along the side of both links, as far out as `cable`, and between them
        // and into the swivel it has some slack
        const cable = 3.1, cx = hx * cable, cy = hy * cable, cz = hz * cable
        root.slack(shoulderCable, -1, 30.6, -3.1, sx + ux * 3.6 + cx, sy + uy * 3.6 + cy, sz + uz * 3.6 + cz, 0, 1, 0, 10.5, hx, hy, hz)
        const fx = sx + ux * (reach - 2.2) + cx, fy = sy + uy * (reach - 2.2) + cy, fz = sz + uz * (reach - 2.2) + cz
        const tx = ex + lx * 3.6 + cx, ty = ey + ly * 3.6 + cy, tz = ez + lz * 3.6 + cz
        root.slack(elbowCable, fx, fy, fz, tx, ty, tz, ex - (fx + tx) / 2, ey - (fy + ty) / 2, ez - (fz + tz) / 2, 6.5, hx, hy, hz)
    }
    // The turn that lays a thing drawn along x from one point to the next: x is the way there, and
    // its z comes as near to the pins of the joints (h) as it can
    function turn(xx, xy, xz, hx, hy, hz) {
        const d = hx * xx + hy * xy + hz * xz
        let zx = hx - xx * d, zy = hy - xy * d, zz = hz - xz * d
        const n = Math.hypot(zx, zy, zz)
        if (n > 0.001) { zx /= n; zy /= n; zz /= n } else { zx = 0; zy = 0; zz = 1 }
        const yx = zy * xz - zz * xy, yy = zz * xx - zx * xz, yz = zx * xy - zy * xx
        const t = xx + yy + zz
        if (t > 0) {
            const s = Math.sqrt(t + 1) * 2
            return Qt.quaternion(s / 4, (yz - zy) / s, (zx - xz) / s, (xy - yx) / s)
        }
        if (xx > yy && xx > zz) {
            const s = Math.sqrt(1 + xx - yy - zz) * 2
            return Qt.quaternion((yz - zy) / s, s / 4, (yx + xy) / s, (zx + xz) / s)
        }
        if (yy > zz) {
            const s = Math.sqrt(1 + yy - xx - zz) * 2
            return Qt.quaternion((zx - xz) / s, (yx + xy) / s, s / 4, (zy + yz) / s)
        }
        const s = Math.sqrt(1 + zz - xx - yy) * 2
        return Qt.quaternion((xy - yx) / s, (zx + xz) / s, (zy + yz) / s, s / 4)
    }
    // Lays the pieces of a cable along a curve of the length `length` from a to b, which bows out
    // to the side of o, further the more the joint closes
    function slack(pieces, ax, ay, az, bx, by, bz, ox, oy, oz, length, hx, hy, hz) {
        let tx = bx - ax, ty = by - ay, tz = bz - az
        const d = Math.hypot(tx, ty, tz)
        tx /= d; ty /= d; tz /= d
        const ot = ox * tx + oy * ty + oz * tz, oh = ox * hx + oy * hy + oz * hz
        ox -= tx * ot + hx * oh; oy -= ty * ot + hy * oh; oz -= tz * ot + hz * oh
        const o = Math.hypot(ox, oy, oz)
        if (o > 0.001) { ox /= o; oy /= o; oz /= o } else { ox = 0; oy = 1; oz = 0 }
        const rise = d < length ? 2 * Math.min(3.5, Math.sqrt(3 * d * (length - d) / 8)) : 0
        const cx = (ax + bx) / 2 + ox * rise, cy = (ay + by) / 2 + oy * rise, cz = (az + bz) / 2 + oz * rise
        let x = ax, y = ay, z = az
        for (let i = 0; i < 7; i++) {
            const s = (i + 1) / 7, u = (1 - s) * (1 - s), v = 2 * s * (1 - s), w = s * s
            const nx = ax * u + cx * v + bx * w, ny = ay * u + cy * v + by * w, nz = az * u + cz * v + bz * w
            const far = Math.hypot(nx - x, ny - y, nz - z), piece = pieces.objectAt(i)
            if (piece) {
                piece.position = Qt.vector3d(x, y, z)
                piece.rotation = root.turn((nx - x) / far, (ny - y) / far, (nz - z) / far, hx, hy, hz)
                piece.scale = Qt.vector3d(far, 1, 1)
            }
            x = nx; y = ny; z = nz
        }
    }
    component Piece: Model {
        source: "meshes/strand_mesh.mesh"
        materials: [rubber_material]
    }
    Node {
        parent: swivel
        Repeater3D { id: shoulderCable; model: 7; Piece {} }
        Repeater3D { id: elbowCable; model: 7; Piece {} }
    }
}
