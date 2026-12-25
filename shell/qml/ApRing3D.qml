// A ring that spreads on the floor around a machine: it lies there, so what stands before it
// hides it, as it would.
//   ApRing3D { u: 3.2; v: 1.2; tint: "orange"; from: 0.75; by: 0.7; running: true }
import QtQuick
import QtQuick3D

ApMesh3D {
    id: ring

    /// Where its middle is, in sides of a machine
    property real u: 0
    property real v: 0
    property color tint: ApStyle.orange
    /// Its radius when it begins, and how far it spreads
    property real from: 0.75
    property real by: 0.7
    /// It spreads in this time, waits this long before it does and this long after
    property int spread: 1800
    property int before: 0
    property int after: 0
    property bool running: false
    property real grow: 0
    /// It stands as it begins where nothing is to move
    readonly property real grown: ApStyle.calm ? 0 : grow

    visible: running && (ApStyle.calm || grow > 0 && grow < 1)
    parts: [{ ring: [0, 0, 0], r: 1, wide: 0.05 }]
    position: Qt.vector3d(u * s, 0.012 * s, v * s)
    readonly property real size: from + grown * by
    scale: Qt.vector3d(size, 1, size)
    castsShadows: false
    receivesShadows: false
    materials: PrincipledMaterial {
        lighting: PrincipledMaterial.NoLighting
        alphaMode: PrincipledMaterial.Blend
        baseColor: ring.tint
        opacity: (1 - ring.grown) * 0.9
    }
    SequentialAnimation on grow {
        running: ring.running && !ApStyle.calm
        loops: Animation.Infinite
        PauseAnimation { duration: ring.before }
        NumberAnimation { from: 0; to: 1; duration: ring.spread; easing.type: Easing.OutCubic }
        PauseAnimation { duration: ring.after }
    }
}
