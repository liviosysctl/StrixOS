// A picture in three dimensions in a note of the slide, lit as the building in its middle is
// (ApScene3D), so that what stands around the building is of the same make. It carries what the
// note says:
//   machine  the three parts of this machine lifted apart (ApMachine3D); what turns in it lies
//            flat over it (ApMachineTurning)
//   door     the way out of the to-dos: a corridor with a box for every open to-do, a door, and
//            someone on the way to it (ApDoor3D)
//   rail     the day: a rail from morning to night, every appointment a block on it, and
//            someone standing where it is now (ApRail3D)
// A picture is drawn when something in it moves and not otherwise; it is made of few models
// (ApBlocks3D), so that the times it moves cost little too.
//   ApProp3D { kind: "machine"; shares: [0.05, 0.28, 0.89] }
import QtQuick
import QtQuick3D
import Quickshell

View3D {
    id: prop

    property string kind: "machine"
    /// The QML file of the employees' figure, where import.sh of ApertureAssets put it; where
    /// it is missing they are drawn
    property string figure: "file://" + (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/human/Human.qml"
    /// Nothing moves while the slide is not up
    property bool live: true
    /// machine: how full processor, memory and disk are, 0 to 1
    property var shares: [0, 0, 0]
    /// door: how many to-dos are open, and whether anyone is there to do them
    property int open: 0
    property bool manned: true
    /// rail: the first and last hour it shows, the hour it is, and the appointments as
    /// { from, to } in hours
    property real dayFrom: 8
    property real dayTo: 22
    property real hour: 12
    property var blocks: []

    readonly property color cyan: ApStyle.theme
    readonly property color hot: ApStyle.orange
    readonly property color dark: "#3c4046"
    /// machine: the arm over the platter of the disk (a part of ApBlocks3D), which is drawn
    /// twice: in the picture, and over what turns under it
    readonly property var arm: ({ at: [11, 11, 30], size: [40, 2.5, 5], turn: -20, pivot: [30, 30] })
    /// From where it is seen, and where the things in it lie
    readonly property ApPropView view: ApPropView {
        kind: prop.kind
        width: prop.width
        height: prop.height
        dayFrom: prop.dayFrom
        dayTo: prop.dayTo
        hour: prop.hour
        blocks: prop.blocks
    }

    environment: SceneEnvironment {
        backgroundMode: SceneEnvironment.Transparent
        antialiasingMode: SceneEnvironment.MSAA
        antialiasingQuality: SceneEnvironment.VeryHigh
        aoEnabled: true
        aoStrength: 60
        aoDistance: 40
        aoSoftness: 40
        aoSampleRate: 4
    }
    camera: cam
    Node {
        position: prop.view.frame.at
        eulerRotation: prop.view.frame.turn
        OrthographicCamera {
            id: cam
            z: 3000
            horizontalMagnification: prop.view.k
            verticalMagnification: prop.view.k
            clipNear: 10
            clipFar: 8000
        }
    }
    // The light of the building
    DirectionalLight {
        eulerRotation: Qt.vector3d(-52, -18, 0)
        brightness: 1.25
        ambientColor: Qt.rgba(0.42, 0.43, 0.46, 1)
        castsShadow: true
        shadowFactor: 58
        shadowMapQuality: Light.ShadowMapQualityHigh
        shadowMapFar: 5000
        softShadowQuality: Light.PCF16
        pcfFactor: 4
    }
    DirectionalLight { eulerRotation: Qt.vector3d(-20, 120, 0); brightness: 0.35 }

    Loader3D {
        asynchronous: true
        sourceComponent: prop.kind === "machine" ? machine : prop.kind === "door" ? door : rail
    }
    Component { id: machine; ApMachine3D { picture: prop } }
    Component { id: door; ApDoor3D { picture: prop } }
    Component { id: rail; ApRail3D { picture: prop } }

    // What turns in the picture of this machine
    Loader {
        anchors.fill: parent
        asynchronous: true
        active: prop.kind === "machine"
        sourceComponent: ApMachineTurning { picture: prop; live: prop.live; load: prop.shares[0] || 0 }
    }
}
