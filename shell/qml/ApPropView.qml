// From where the small pictures of the notes are seen (ApProp3D), and with that where a thing
// of one lies in it: so a note can lay out what it writes around a picture before the picture
// is there, or without Qt Quick 3D at all. Seen from one side, without perspective, so a place
// is a sum and nothing has to be asked of the picture.
//   ApPropView { kind: "rail"; width: 410; height: 98 }
import QtQuick

QtObject {
    id: view

    property string kind: "machine"
    property real width: 0
    property real height: 0
    /// rail: the first and last hour it shows, the hour it is, and the appointments as
    /// { from, to } in hours
    property real dayFrom: 8
    property real dayTo: 22
    property real hour: 12
    property var blocks: []

    /// What the picture takes of its world across and up, where its middle is, and from where
    /// it is seen
    readonly property var frame: kind === "machine" ? { w: 215, h: 312, at: Qt.vector3d(0, 92, 0), turn: Qt.vector3d(-35.264, 45, 0) }
        : kind === "door" ? { w: 446, h: 168, at: Qt.vector3d(0, 40, 0), turn: Qt.vector3d(-17, -12, 0) }
        : { w: 446, h: 106, at: Qt.vector3d(0, 20, 0), turn: Qt.vector3d(-17, -12, 0) }
    /// How high the picture is for one of width
    readonly property real tall: frame.h / frame.w
    /// Pixels for one unit of its world
    readonly property real k: Math.max(0.05, Math.min(width / frame.w, height / frame.h))
    /// Where a place of its world lies in the picture
    function project(p) {
        const pitch = frame.turn.x * Math.PI / 180, yaw = frame.turn.y * Math.PI / 180
        const x = p.x - frame.at.x, y = p.y - frame.at.y, z = p.z - frame.at.z
        const right = x * Math.cos(yaw) - z * Math.sin(yaw)
        const up = x * Math.sin(pitch) * Math.sin(yaw) + y * Math.cos(pitch) + z * Math.sin(pitch) * Math.cos(yaw)
        return Qt.point(width / 2 + right * k, height / 2 - up * k)
    }

    /// machine: where a corner of a part lies in the picture (0 processor, 1 memory, 2 disk;
    /// the right one, or with a side of -1 the left one), for the leader to what is written
    /// beside it
    function corner(i, side) { const s = side || 1; return project(Qt.vector3d(55 * s, [216, 108, 0][i] + 4, -45 * s)) }
    /// machine: where it stands on its piece of floor
    readonly property point foot: project(Qt.vector3d(0, -20, 65))
    /// door: the opening of the door, and the box with a number, of so many
    readonly property point door: project(Qt.vector3d(146, 60, -40))
    function box(i, of) { return project(Qt.vector3d(100 - 37 * (Math.min(8, of) - 1 - i), 29, -21)) }

    /// rail: where an hour lies along it in its world, and in the picture under its front edge
    function along(h) { return -210 + Math.max(0, Math.min(1, (h - dayFrom) / Math.max(1, dayTo - dayFrom))) * 420 }
    function hourAt(h) { return project(Qt.vector3d(along(h), -6, 26)) }
    /// rail: the head of whoever stands at now
    readonly property point keeper: project(Qt.vector3d(along(hour), 50, 17))
    /// rail: the appointments as they lie on it: { from, to, x0, x1, z, deep }. Those that lie
    /// over one another share its depth, the first and longest at the back
    readonly property var laid: {
        const out = blocks.map(b => ({ from: b.from, to: b.to, x0: along(b.from), x1: Math.max(along(b.from) + 8, along(b.to)), lane: 0, z: 0, deep: 30 }))
        let group = [], end = -Infinity
        const close = () => {
            const lanes = 1 + Math.max(0, ...group.map(b => b.lane)), deep = 30 / lanes
            for (const b of group) { b.deep = deep - (lanes > 1 ? 1.5 : 0); b.z = -18 + deep * (b.lane + 0.5) }
            group = []
        }
        for (const b of out.slice().sort((a, b) => a.x0 - b.x0 || b.x1 - a.x1)) {
            if (b.x0 >= end - 0.5) { close(); end = -Infinity }
            while (group.some(o => o.lane === b.lane && o.x1 > b.x0 + 0.5)) b.lane++
            group.push(b)
            end = Math.max(end, b.x1)
        }
        close()
        return out
    }
    /// rail: how high the block of an appointment stands (what is over lies low, what runs
    /// stands highest, one before another a little lower), and where its top lies in the picture:
    /// the middle of it, or that `share` of the way along
    function blockHigh(b) { return b.to <= hour ? 7 - Math.min(3, b.lane) : (b.from <= hour ? 44 : 30) - 6 * Math.min(3, b.lane) }
    function blockTop(b, share) { return project(Qt.vector3d(b.x0 + (b.x1 - b.x0) * (share === undefined ? 0.5 : share), blockHigh(b) + 2.4, b.z)) }
}
