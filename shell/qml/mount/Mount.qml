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
    // The arm follows the ball in the socket on the back of the core
    readonly property vector3d shoulder: Qt.vector3d(-6, 29, 0)
    readonly property real reach: 26
    readonly property vector3d port: {
        const r = fork.eulerRotation.x * Math.PI / 180, p = cradle.eulerRotation.z * Math.PI / 180
        return Qt.vector3d(-25 * Math.cos(p), -25 * Math.sin(p) * Math.cos(r), -25 * Math.sin(p) * Math.sin(r))
    }
    readonly property vector3d along: port.minus(shoulder).normalized()
    readonly property vector3d bend: {
        const u = Qt.vector3d(-0.8, 0.6, 0)
        return u.minus(along.times(u.dotProduct(along))).normalized()
    }
    readonly property vector3d elbow: {
        const half = port.minus(shoulder).length() / 2
        return shoulder.plus(along.times(half)).plus(bend.times(Math.sqrt(Math.max(0, reach * reach - half * half))))
    }
    readonly property vector3d hinge: along.crossProduct(bend).normalized()
    // The turn that lays a link (drawn along x, its pins along z) from one joint to the next
    function lay(from, to) {
        const x = to.minus(from).normalized(), z = root.hinge, y = z.crossProduct(x)
        const t = x.x + y.y + z.z
        if (t > 0) {
            const s = Math.sqrt(t + 1) * 2
            return Qt.quaternion(s / 4, (y.z - z.y) / s, (z.x - x.z) / s, (x.y - y.x) / s)
        }
        if (x.x > y.y && x.x > z.z) {
            const s = Math.sqrt(1 + x.x - y.y - z.z) * 2
            return Qt.quaternion((y.z - z.y) / s, s / 4, (y.x + x.y) / s, (z.x + x.z) / s)
        }
        if (y.y > z.z) {
            const s = Math.sqrt(1 + y.y - x.x - z.z) * 2
            return Qt.quaternion((z.x - x.z) / s, (y.x + x.y) / s, s / 4, (z.y + y.z) / s)
        }
        const s = Math.sqrt(1 + z.z - x.x - y.y) * 2
        return Qt.quaternion((x.y - y.x) / s, (z.x + x.z) / s, (z.y + y.z) / s, s / 4)
    }
    Binding { target: upperArm; property: "position"; value: root.shoulder }
    Binding { target: upperArm; property: "rotation"; value: root.lay(root.shoulder, root.elbow) }
    Binding { target: lowerArm; property: "position"; value: root.elbow }
    Binding { target: lowerArm; property: "rotation"; value: root.lay(root.elbow, root.port) }
    // The cable runs along the side of both links, as far out as `cable`, and between them
    // and into the swivel it has some slack: a curve of fixed length from one end to the
    // other, which bows out further the more the joint closes
    readonly property real cable: 3.1
    readonly property vector3d gland: Qt.vector3d(-1, 30.6, -3.1)
    readonly property vector3d upperDir: elbow.minus(shoulder).normalized()
    readonly property vector3d lowerDir: port.minus(elbow).normalized()
    readonly property var shoulderSlack: slack(gland, shoulder.plus(upperDir.times(3.6)).plus(hinge.times(cable)), Qt.vector3d(0, 1, 0), 10.5)
    readonly property var elbowSlack: {
        const a = shoulder.plus(upperDir.times(reach - 2.2)).plus(hinge.times(cable))
        const b = elbow.plus(lowerDir.times(3.6)).plus(hinge.times(cable))
        return slack(a, b, elbow.minus(a.plus(b).times(0.5)), 6.5)
    }
    function slack(a, b, out, length) {
        const d = b.minus(a).length(), t = b.minus(a).normalized(), h = root.hinge
        let o = out.minus(t.times(out.dotProduct(t))).minus(h.times(out.dotProduct(h)))
        o = o.length() > 0.001 ? o.normalized() : Qt.vector3d(0, 1, 0)
        const rise = d < length ? Math.min(3.5, Math.sqrt(3 * d * (length - d) / 8)) : 0
        const c = a.plus(b).times(0.5).plus(o.times(2 * rise))
        const points = []
        for (let i = 0; i <= 7; i++) {
            const s = i / 7
            points.push(a.times((1 - s) * (1 - s)).plus(c.times(2 * s * (1 - s))).plus(b.times(s * s)))
        }
        return points
    }
    // The turn that lays a piece of cable (drawn along x) from one point to the next
    function lie(from, to) {
        const x = to.minus(from).normalized(), h = root.hinge
        let z = h.minus(x.times(h.dotProduct(x)))
        z = z.length() > 0.001 ? z.normalized() : Qt.vector3d(0, 0, 1)
        const y = z.crossProduct(x), t = x.x + y.y + z.z
        if (t > 0) {
            const s = Math.sqrt(t + 1) * 2
            return Qt.quaternion(s / 4, (y.z - z.y) / s, (z.x - x.z) / s, (x.y - y.x) / s)
        }
        if (x.x > y.y && x.x > z.z) {
            const s = Math.sqrt(1 + x.x - y.y - z.z) * 2
            return Qt.quaternion((y.z - z.y) / s, s / 4, (y.x + x.y) / s, (z.x + x.z) / s)
        }
        if (y.y > z.z) {
            const s = Math.sqrt(1 + y.y - x.x - z.z) * 2
            return Qt.quaternion((z.x - x.z) / s, (y.x + x.y) / s, s / 4, (z.y + y.z) / s)
        }
        const s = Math.sqrt(1 + z.z - x.x - y.y) * 2
        return Qt.quaternion((x.y - y.x) / s, (z.x + x.z) / s, (z.y + y.z) / s, s / 4)
    }
    Binding { target: strand; property: "visible"; value: false }
    component Piece: Model {
        required property var points
        required property int index
        source: "meshes/strand_mesh.mesh"
        materials: [rubber_material]
        position: points[index]
        rotation: root.lie(points[index], points[index + 1])
        scale: Qt.vector3d(points[index + 1].minus(points[index]).length(), 1, 1)
    }
    Node {
        parent: swivel
        Repeater3D { model: 7; Piece { points: root.shoulderSlack } }
        Repeater3D { model: 7; Piece { points: root.elbowSlack } }
    }
}
