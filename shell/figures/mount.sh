#!/bin/sh
# mount.sh [OUT]: makes shell/qml/mount (Mount.qml with its meshes) from mount.py, or OUT if
# given. Blender draws the hanger, balsam of Qt Quick 3D turns it into a QML file, the parts the
# shell moves get a name on its root, and the lines that bend the arm are added. Run it after
# changing mount.py; what it makes is kept in the repository, so building StrixOS needs neither
# Blender nor balsam.
set -eu
here=$(dirname "$(realpath "$0")")
repo=$(dirname "$(dirname "$here")")
out=${1:-$repo/shell/qml/mount}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
nix shell --inputs-from "$repo" nixpkgs#blender -c blender -b --factory-startup --python "$here/mount.py" -- "$work/mount.glb" | grep '^MOUNT'
q3=$(nix build --inputs-from "$repo" nixpkgs#qt6.qtquick3d --no-link --print-out-paths)
mkdir "$work/qml"
QT_QPA_PLATFORM=offscreen QT_PLUGIN_PATH="$q3/lib/qt-6/plugins" "$q3/bin/balsam" -o "$work/qml" "$work/mount.glb"
qml=$work/qml/Mount.qml
[ -f "$qml" ] || { echo "balsam made no Mount.qml" >&2; ls "$work/qml" >&2; exit 1; }
for part in head sleeve swivel fork cradle cord strand upperArm lowerArm; do
    grep -q "id: $part\$" "$qml" || { echo "the hanger has no part $part" >&2; exit 1; }
done
for part in head sleeve swivel fork cradle cord; do
    sed -i "0,/    objectName: \"Root\"/s//    objectName: \"Root\"\n    property alias $part: $part/" "$qml"
done
# The arm: the numbers are the ones of mount.py, in the axes of Qt (x to the front, y up, z to
# the side). The ball sits `port` behind the middle of the core and goes round it as the core
# nods and leans; the two links of length `reach` meet at the elbow, which stays above and
# behind the line from the shoulder to the ball, so the arm bends like a knee behind the core.
sed -i '$d' "$qml"
cat >> "$qml" <<'EOF'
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
EOF
sed -i '1i // The hanger of a core (ApCore3D.qml). Made by shell/figures/mount.sh from mount.py: change it there.' "$qml"
mkdir -p "$out"
find "$out" -mindepth 1 -delete
cp -r "$work/qml/." "$out/"
echo "the hanger is in $out"
