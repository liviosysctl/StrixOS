// One of the props Livio supplied, as ApertureAssets/import.sh props installed it
// (~/.local/share/strix/props/<name>/, with props.json beside the folders): loaded only while it
// is wanted, at the scale of the building, standing on its own origin with its front to +z.
// The parts props.json names (a button's cap, a door's leaves, the portal gun's claws) are set by
// `pose`, in the units of props.json: degrees about the part's axis, or metres along it, from
// where the part stands in the model.
//   ApPropModel3D { dir: "file:///…/props/"; name: "pedestalButton"; metre: 60; pose: ({ button: -0.03 }) }
import QtQuick
import QtQuick3D

Node {
    id: prop

    /// The folder of the props, ending in a slash, as a file:// URL
    property string dir: ""
    /// Its name in props.json
    property string name: ""
    /// Units of the scene for one metre of the model
    property real metre: 60
    /// Where its parts stand: { part: value }
    property var pose: ({})
    /// Where parts stand off besides: { part: [x, y, z] }, metres in the model's frame
    property var shift: ({})
    /// Loaded only while this is true
    property bool active: true
    /// Drawn only while this is true: what a scene brings in one after the other
    property bool shown: true
    /// Only its colours, without the maps of its surface (ApSoftMaps): all there is to be seen of
    /// them where it is a few dozen pixels large
    property bool plain: true
    readonly property var item: model.item
    /// It is there with its pictures, and seen
    readonly property bool ready: model.status === Loader3D.Ready && item !== null && maps.ready

    // What props.json says of it: its file and its parts
    readonly property var entry: dir === "" || name === "" ? null : ApPropList.entry(name)
    Binding { target: ApPropList; property: "dir"; value: prop.dir; when: prop.dir !== ""; restoreMode: Binding.RestoreNone }
    scale: Qt.vector3d(metre, metre, metre)
    Loader3D {
        asynchronous: true
        id: model
        active: prop.active && prop.entry !== null
        source: prop.entry ? prop.dir + prop.name + "/" + prop.entry.file : ""
        visible: maps.ready && prop.shown
        onLoaded: prop.keep()
    }
    ApSoftMaps { id: maps; figure: model.item; file: model.source; plain: prop.plain }

    /// How each moving part stands in the model, taken once it is loaded
    property var rest: ({})
    function keep() {
        const r = {}
        for (const part of (entry ? entry.parts : [])) {
            const node = model.item[part.name]
            if (!node) continue
            // props.json gives the axes in the model's frame and metres: a turn is about the
            // axis as the part sees it, a move along it as its parent sees it, in its units
            const axis = Qt.vector3d(part.axis[0], part.axis[1], part.axis[2])
            const turns = part.move === "rotate"
            // Copies: a value read from a property follows the property
            const at = node.position, turn = node.rotation
            r[part.name] = { node: node, rotation: Qt.quaternion(turn.scalar, turn.x, turn.y, turn.z),
                position: Qt.vector3d(at.x, at.y, at.z), turns: turns,
                axis: turns ? along(node, axis).normalized() : along(node.parent, axis) }
        }
        rest = r
        place()
    }
    /// A metre along a direction of the model, as a node sees it
    function along(node, axis) {
        return node.mapPositionFromNode(model.item, axis).minus(node.mapPositionFromNode(model.item, Qt.vector3d(0, 0, 0)))
    }
    onPoseChanged: place()
    onShiftChanged: place()
    function place() {
        for (const name in pose) {
            const r = rest[name]
            if (!r) continue
            const v = pose[name]
            if (r.turns) r.node.rotation = r.rotation.times(Quaternion.fromAxisAndAngle(r.axis, v))
            else r.node.position = r.position.plus(r.axis.times(v))
        }
        for (const name in shift) {
            const r = rest[name], d = shift[name]
            if (!r || r.turns) continue
            r.node.position = r.node.position.plus(along(r.node.parent, Qt.vector3d(d[0], d[1], d[2])))
        }
    }
}
