// The announcer of Aperture's sheet: a loudspeaker that comes down on its cable when someone has
// something to say, and goes up again. It is the figure StrixOS brings itself; where Livio has
// put a model of his own (ApertureAssets), that one hangs there instead (ApCore3D, ApGlados).
// It swings a little, turns to and fro, and its lamp glows in the colour of who speaks, brighter
// with every word. `down` is how far it has come down: 0 above the picture, 1 hanging.
//   ApUnit3D { tint: "#3cc4bd"; down: 1; speaking: true }
import QtQuick
import QtQuick3D

Item {
    id: unit

    property color tint: ApStyle.theme
    property real down: 1
    property bool speaking: false
    readonly property bool ready: true

    property real swing: 0
    property real turn: 0
    /// 1 turns it the other way round: for the left side of the picture, where it looks to the right
    property bool mirrored: false
    /// How bright the lamp is: it flickers with the voice
    property real level: 0.35
    /// Someone can see it: it is there, not drawn up, and not in a window that is hidden
    readonly property bool seen: visible && down > 0.001 && Window.visibility !== Window.Hidden
    SequentialAnimation on swing {
        loops: Animation.Infinite
        running: unit.seen && !ApStyle.calm
        NumberAnimation { from: -3; to: 3; duration: 2100; easing.type: Easing.InOutSine }
        NumberAnimation { from: 3; to: -3; duration: 2100; easing.type: Easing.InOutSine }
    }
    Behavior on turn { NumberAnimation { duration: ApStyle.ms(900); easing.type: Easing.InOutCubic } }
    Behavior on level { NumberAnimation { duration: ApStyle.ms(90) } }
    Timer {
        interval: 110
        running: unit.seen
        repeat: true
        property int n: 0
        onTriggered: {
            unit.level = unit.speaking ? 0.45 + Math.random() * 0.55 : 0.35
            n += 1
            if (n % 28 === 0) unit.turn = (Math.random() - 0.5) * 40
        }
    }

    View3D {
        anchors.fill: parent
        visible: unit.down > 0.001
        camera: eye
        environment: SceneEnvironment { backgroundMode: SceneEnvironment.Transparent; antialiasingMode: SceneEnvironment.MSAA; antialiasingQuality: SceneEnvironment.High }
        PerspectiveCamera { id: eye; position: Qt.vector3d(0, 0, 190); fieldOfView: 30; clipNear: 1; clipFar: 1000 }
        DirectionalLight { eulerRotation: Qt.vector3d(-38, -28, 0); brightness: 1.9; ambientColor: Qt.rgba(0.35, 0.36, 0.38, 1) }
        DirectionalLight { eulerRotation: Qt.vector3d(10, 150, 0); brightness: 0.5 }

        component Part: Model {
            property color colour: "#f1f2f4"
            property real rough: 0.45
            property color glow: "#000000"
            materials: PrincipledMaterial { baseColor: parent.colour; roughness: parent.rough; emissiveFactor: Qt.vector3d(parent.glow.r, parent.glow.g, parent.glow.b) }
        }

        Node {
            y: 60 + (1 - unit.down) * 130
            eulerRotation.z: unit.swing * unit.down
            // The cable, and the plug it ends in
            Part { source: "#Cylinder"; position: Qt.vector3d(0, 14, 0); scale: Qt.vector3d(0.012, 1.3, 0.012); colour: "#24272b"; rough: 0.7 }
            Part { source: "#Cylinder"; position: Qt.vector3d(0, -52, 0); scale: Qt.vector3d(0.04, 0.06, 0.04); colour: "#3c4046" }
            Node {
                y: -68
                scale: Qt.vector3d(0.62, 0.62, 0.62)
                // Seen a little from the side and from above, so the horn shows its length
                eulerRotation: Qt.vector3d(10, (unit.mirrored ? 34 : -34) + unit.turn, 0)
                // The yoke the loudspeaker hangs in
                Part { source: "#Cube"; position: Qt.vector3d(0, 21, -10); scale: Qt.vector3d(0.4, 0.03, 0.07); colour: "#4b4f54" }
                Part { source: "#Cube"; position: Qt.vector3d(-19, 11, -10); scale: Qt.vector3d(0.03, 0.22, 0.07); colour: "#4b4f54" }
                Part { source: "#Cube"; position: Qt.vector3d(19, 11, -10); scale: Qt.vector3d(0.03, 0.22, 0.07); colour: "#4b4f54" }
                // Its housing behind, a collar, and the horn that opens to the front
                Part { source: "#Cylinder"; position: Qt.vector3d(0, 0, -26); eulerRotation.x: 90; scale: Qt.vector3d(0.26, 0.24, 0.26) }
                Part { source: "#Cylinder"; position: Qt.vector3d(0, 0, -12); eulerRotation.x: 90; scale: Qt.vector3d(0.3, 0.05, 0.3); colour: "#4b4f54" }
                Part { source: "#Cone"; position: Qt.vector3d(0, 0, 8); eulerRotation.x: -90; scale: Qt.vector3d(0.56, 0.44, 0.56) }
                // The mouth of the horn: a dark grille with a rim, and three slats before it
                Part { source: "#Cylinder"; position: Qt.vector3d(0, 0, 30.2); eulerRotation.x: 90; scale: Qt.vector3d(0.47, 0.006, 0.47); colour: "#33373d"; rough: 0.9 }
                Repeater3D {
                    model: 3
                    Part {
                        required property int index
                        source: "#Cube"
                        position: Qt.vector3d(0, (index - 1) * 11, 31)
                        scale: Qt.vector3d(index === 1 ? 0.42 : 0.34, 0.02, 0.012)
                        colour: "#aeb3ba"
                    }
                }
                // The lamp on top of the housing: the colour of who speaks
                Part { source: "#Cylinder"; position: Qt.vector3d(0, 14, -26); scale: Qt.vector3d(0.11, 0.05, 0.11); colour: "#3c4046" }
                Part {
                    source: "#Sphere"
                    position: Qt.vector3d(0, 19, -26)
                    scale: Qt.vector3d(0.12, 0.12, 0.12)
                    colour: unit.tint
                    glow: Qt.rgba(unit.tint.r * unit.level, unit.tint.g * unit.level, unit.tint.b * unit.level, 1)
                    rough: 0.2
                }
            }
        }
    }
}
