// The building of ApScene in three dimensions, as the investment slides show theirs: lit from
// one side, with soft shadows and darkness in the corners, seen from above at an angle without
// perspective. The rooms have tiled floors and walls with dark tops, the machines are cabinets
// with a vent, a lamp and a bar that rises with their load, and the house is furnished: people,
// barrels, a line along the street, pipes over the walls. ApScene says what stands where and
// puts its own notes over this picture; without Qt Quick 3D it draws the building itself.
//
// What it costs is the number of things the renderer is handed for every frame, three times each
// (for the light, for the darkness in the corners, and to be seen), not how large they are: so
// everything that stands still is one solid with one material (ApHouse3D, ApMachines3D,
// ApBelt3D by ApMesh3D), and names share one picture. It comes together over some frames, a part
// in each, so that nothing stops while it does (`built`), and is shown when it is `whole`.
import QtQuick
import QtQuick3D

View3D {
    id: view

    /// The ApScene this is the picture of
    required property var scene
    readonly property real s: 100
    /// Nothing moves and nothing is drawn while the slide is up
    readonly property bool live: scene.live
    visible: live

    // ------------------------------------------------------------------ Coming together
    /// How many steps of it are done. What takes the time is not how much a step brings but
    /// whether it is of a kind that was not drawn yet: Qt compiles a shader for every kind of
    /// material and every pass it is drawn in, on the thread that draws, up to a twentieth of a
    /// second for a lit one, once for as long as the shell runs. So no step brings two of them:
    ///   0 the house   1 its shadow, the names   2 the machines   3 the conveyor, the chamber
    ///   4 its door    5 its button              6 … the people, one by one
    property int built: 0
    readonly property int people: scene.lanes.length
    /// All of it is there and has been drawn
    readonly property bool whole: built >= 7 + people
    FrameAnimation {
        running: view.live && !view.whole
        // Not in every frame, so that the sheet itself moves on between two steps
        onTriggered: if (currentFrame % 3 === 2) view.built += 1
    }

    environment: SceneEnvironment {
        backgroundMode: SceneEnvironment.Transparent
        antialiasingMode: SceneEnvironment.MSAA
        antialiasingQuality: SceneEnvironment.High
        aoEnabled: true
        aoStrength: 70
        aoDistance: 90
        aoSoftness: 45
        aoSampleRate: 4
    }
    camera: cam
    OrthographicCamera {
        id: cam
        readonly property vector3d aim: Qt.vector3d(view.scene.aim.x * view.s, 0, view.scene.aim.y * view.s)
        position: Qt.vector3d(aim.x + 0.5774 * 6000, 0.5774 * 6000, aim.z + 0.5774 * 6000)
        eulerRotation: Qt.vector3d(-35.264, 45, 0)
        horizontalMagnification: view.scene.plan.k / view.s
        verticalMagnification: view.scene.plan.k / view.s
        clipNear: 10
        clipFar: 20000
    }
    DirectionalLight {
        eulerRotation: Qt.vector3d(-52, -18, 0)
        brightness: 1.25
        ambientColor: Qt.rgba(0.42, 0.43, 0.46, 1)
        castsShadow: true
        shadowFactor: 62
        shadowMapQuality: Light.ShadowMapQualityVeryHigh
        shadowMapFar: 12000
        softShadowQuality: Light.PCF16
        pcfFactor: 6
    }
    DirectionalLight { eulerRotation: Qt.vector3d(-20, 120, 0); brightness: 0.35 }

    // What everything that is painted is made of: its colours are in the meshes, and the lines
    // between the tiles come from one picture of a tile
    PrincipledMaterial {
        id: skin
        roughness: 0.6
        metalness: 0
        baseColorMap: Texture {
            sourceItem: Rectangle { width: 96; height: 96; color: "#fbfbfc"; border.width: 2; border.color: "#c3c7cd" }
            tilingModeHorizontal: Texture.Repeat
            tilingModeVertical: Texture.Repeat
            generateMipmaps: true
            mipFilter: Texture.Linear
        }
    }

    ApHouse3D {
        scene: view.scene
        s: view.s
        paint: skin
        // The hole is the conveyor's; the same whether it is there already or not
        hole: belt.hole
        doorZ: chambered.doorZ
        casts: view.built >= 1
    }
    Loader3D {
        active: view.built >= 2
        sourceComponent: ApMachines3D { scene: view.scene; s: view.s; paint: skin; live: view.live }
    }
    ApBelt3D {
        id: belt
        visible: view.built >= 3
        scene: view.scene
        s: view.s
        paint: skin
        live: view.live
    }

    // ------------------------------------------------------------------ What is marked
    // Rings on the floor around a machine that is down, and around the one the stage speaks of
    Repeater3D {
        model: 3
        ApRing3D {
            required property int index
            readonly property var box: view.scene.faulty[index] || null
            s: view.s
            u: box ? box.u + 0.5 : 0
            v: box ? box.v + 0.5 : 0
            running: view.live && box !== null && !(view.scene.marked && view.scene.marked.id === box.id)
        }
    }
    Repeater3D {
        model: 3
        ApRing3D {
            required property int index
            readonly property var box: view.scene.marked
            s: view.s
            u: box ? box.u + 0.5 : 0
            v: box ? box.v + 0.5 : 0
            tint: ApStyle.mood(ApStage.focus ? ApStage.focus.tone : "info")
            from: 0.8
            by: 0.9
            spread: 1560
            before: index * 520
            after: (2 - index) * 520
            running: view.live && box !== null
        }
    }

    // ------------------------------------------------------------------ The people
    ApStaff3D {
        scene: view.scene
        belt: belt
        s: view.s
        live: view.live
        here: Math.max(0, view.built - 5)
    }

    // ------------------------------------------------------------------ The test chamber
    // Where the portals show what loads (ApPortalScene3D), with the round door in its left wall
    // that opens while someone logs in, and the button GLaDOS presses to start what loads
    ApPortalScene3D {
        id: chambered
        readonly property var room: view.scene.chamber || { u: -100, v: 0, w: view.scene.chamberW }
        readonly property var wanted: ApStage.load
        visible: view.scene.chamber !== null && view.built >= 3
        position: Qt.vector3d(room.u * view.s, 0, room.v * view.s)
        s: view.s
        w: room.w
        d: view.scene.deep
        wallH: view.scene.wallH
        props: view.scene.propsDir
        human: view.scene.humanModel
        live: view.live && view.scene.chamber !== null
        toCamera: 45
        facing: Qt.vector3d(-35.264, 45, 0)
        kind: !wanted || ApStyle.calm || (wanted.kind === "restart" && view.scene.find(wanted.machine || "")) ? "" : (wanted.kind || "start")
        onSounded: name => view.scene.sounded(name)
        onMoved: (kind, size) => view.scene.moved(kind, size)
        ApPropModel3D {
            dir: view.scene.propsDir
            name: "roundDoor"
            shown: view.built >= 4
            metre: 0.57 * view.s
            position: Qt.vector3d(-0.08 * view.s, 0, chambered.doorZ * view.s)
            eulerRotation.y: 90
            // The leaves step back into the wall, then slide apart inside it
            readonly property real back: Math.min(1, chambered.doorShown / 0.3)
            readonly property real apart: Math.max(0, (chambered.doorShown - 0.3) / 0.7)
            pose: ({ leafLeft: -0.5 * apart, leafRight: 0.5 * apart })
            shift: ({ leafLeft: [0, 0, -0.12 * back], leafRight: [0, 0, -0.12 * back] })
        }
        ApPropModel3D {
            id: pedestal
            dir: view.scene.propsDir
            name: "pedestalButton"
            shown: view.built >= 5
            metre: 0.6 * view.s
            position: Qt.vector3d(0.62 * view.s, 0, 1.95 * view.s)
            eulerRotation.y: 45
            property real pressed: 0
            pose: ({ button: -0.0394 * pressed })
            SequentialAnimation {
                id: press
                NumberAnimation { target: pedestal; property: "pressed"; to: 1; duration: ApStyle.ms(110); easing.type: Easing.OutCubic }
                PauseAnimation { duration: ApStyle.ms(160) }
                NumberAnimation { target: pedestal; property: "pressed"; to: 0; duration: ApStyle.ms(340); easing.type: Easing.InOutCubic }
            }
        }
        onWantedChanged: if (wanted && view.live) { press.restart(); view.scene.sounded("press") }
    }
}
