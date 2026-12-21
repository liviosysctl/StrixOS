// The building of ApScene in three dimensions, as the investment slides show theirs: lit from
// one side, with soft shadows and darkness in the corners, seen from above at an angle without
// perspective. The rooms have tiled floors and walls with dark tops, the machines are cabinets
// with a vent, a lamp and a bar that rises with their load, and the house is furnished: people,
// barrels, a line along the street, pipes over the walls. ApScene says what stands where and
// puts its own notes over this picture; without Qt Quick 3D it draws the building itself.
import QtQuick
import QtQuick3D

View3D {
    id: view

    /// The ApScene this is the picture of
    required property var scene
    readonly property var plan: scene.plan
    readonly property real s: 100
    readonly property real wall: 0.16
    readonly property color cyan: ApStyle.theme
    /// Nothing moves and nothing is drawn while the slide is up
    readonly property bool live: scene.live
    visible: live

    environment: SceneEnvironment {
        backgroundMode: SceneEnvironment.Transparent
        antialiasingMode: SceneEnvironment.MSAA
        antialiasingQuality: SceneEnvironment.VeryHigh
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
        horizontalMagnification: view.plan.k / view.s
        verticalMagnification: view.plan.k / view.s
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

    // A box of the building: its middle and its sides in sides of a machine, tiled or plain
    component Box: Model {
        id: box
        property real cx: 0
        property real cy: 0
        property real cz: 0
        property real sx: 1
        property real sy: 1
        property real sz: 1
        property color colour: "#ffffff"
        /// How many tiles lie across and up its faces; 0 for a plain box
        property real tu: 0
        property real tv: 0
        property color glow: "#000000"
        property real seen: 1
        property real rough: 0.6
        source: "#Cube"
        position: Qt.vector3d(cx * view.s, cy * view.s, cz * view.s)
        scale: Qt.vector3d(sx, sy, sz)
        materials: PrincipledMaterial {
            baseColor: box.colour
            baseColorMap: box.tu > 0 ? tiles : null
            roughness: box.rough
            metalness: 0
            emissiveFactor: Qt.vector3d(box.glow.r, box.glow.g, box.glow.b)
            opacity: box.seen
            alphaMode: box.seen < 1 ? PrincipledMaterial.Blend : PrincipledMaterial.Opaque
        }
        Texture {
            id: tiles
            sourceItem: Rectangle { width: 96; height: 96; color: "#fbfbfc"; border.width: 2; border.color: "#c3c7cd" }
            scaleU: Math.max(1, Math.round(box.tu))
            scaleV: Math.max(1, Math.round(box.tv))
            tilingModeHorizontal: Texture.Repeat
            tilingModeVertical: Texture.Repeat
            generateMipmaps: true
            mipFilter: Texture.Linear
        }
        castsShadows: seen >= 1
    }
    component Barrel: Model {
        property real cx: 0
        property real cz: 0
        source: "#Cylinder"
        position: Qt.vector3d(cx * view.s, 30, cz * view.s)
        scale: Qt.vector3d(0.42, 0.6, 0.42)
        materials: PrincipledMaterial { baseColor: "#7d8794"; roughness: 0.45; metalness: 0.3 }
    }

    // The base, in four pieces around the shaft of the hatch at the end of the conveyor: a
    // real hole, so what falls in is hidden by its near rims as it would be
    Repeater3D {
        model: 4
        Box {
            required property int index
            readonly property real x0: index === 1 ? belt.hole1 : index > 1 ? belt.hole0 : -0.6
            readonly property real x1: index === 0 ? belt.hole0 : index > 1 ? belt.hole1 : view.plan.maxU
            readonly property real z0: index === 3 ? belt.z0 + belt.holeZ : -0.6
            readonly property real z1: index === 2 ? belt.z0 - belt.holeZ : view.plan.maxV
            cx: (x0 + x1) / 2; cy: -view.scene.baseH / 2 - 0.03; cz: (z0 + z1) / 2
            sx: x1 - x0; sy: view.scene.baseH; sz: z1 - z0
            colour: "#b4b8c0"; rough: 0.8
        }
    }

    // The rooms
    Repeater3D {
        model: view.plan.rooms
        Node {
            id: room
            required property var modelData
            readonly property real u0: modelData.u
            readonly property real v0: modelData.v
            readonly property real w: modelData.w
            readonly property real d: view.scene.deep
            readonly property real h: view.scene.wallH
            /// The test chamber: no machines, and the round door in its left wall
            readonly property bool chamber: !!modelData.chamber
            Box { cx: room.u0 + room.w / 2; cy: -0.015; cz: room.v0 + room.d / 2; sx: room.w; sy: 0.03; sz: room.d; tu: room.w / 0.85; tv: room.d / 0.85; rough: 0.35 }
            // The walls behind, and their dark tops
            Box { cx: room.u0 + room.w / 2 - view.wall / 2; cy: room.h / 2; cz: room.v0 - view.wall / 2; sx: room.w + view.wall; sy: room.h; sz: view.wall; tu: room.w / 0.85; tv: room.h / 0.425 }
            Box { visible: !room.chamber; cx: room.u0 - view.wall / 2; cy: room.h / 2; cz: room.v0 + room.d / 2; sx: view.wall; sy: room.h; sz: room.d; tu: room.d / 0.85; tv: room.h / 0.425 }
            // The chamber's left wall has the opening of its door: a piece either side, one over it
            Repeater3D {
                model: room.chamber ? [[0, chambered.doorZ - chambered.doorHalf, 0, room.h], [chambered.doorZ + chambered.doorHalf, room.d, 0, room.h],
                    [chambered.doorZ - chambered.doorHalf, chambered.doorZ + chambered.doorHalf, chambered.doorHigh, room.h]] : []
                Box {
                    required property var modelData
                    cx: room.u0 - view.wall / 2; cy: (modelData[2] + modelData[3]) / 2; cz: room.v0 + (modelData[0] + modelData[1]) / 2
                    sx: view.wall; sy: modelData[3] - modelData[2]; sz: modelData[1] - modelData[0]
                    tu: sz / 0.85; tv: sy / 0.425
                }
            }
            Box { cx: room.u0 + room.w / 2 - view.wall / 2; cy: room.h + 0.03; cz: room.v0 - view.wall / 2; sx: room.w + view.wall + 0.04; sy: 0.06; sz: view.wall + 0.04; colour: "#4b4f54" }
            Box { cx: room.u0 - view.wall / 2; cy: room.h + 0.03; cz: room.v0 + room.d / 2; sx: view.wall + 0.04; sy: 0.06; sz: room.d + 0.04; colour: "#4b4f54" }
            // A pipe along the wall, and the tray the cables of the machines run in
            Model {
                visible: !room.chamber
                source: "#Cylinder"
                position: Qt.vector3d((room.u0 + room.w / 2) * view.s, (room.h - 0.3) * view.s, (room.v0 + 0.1) * view.s)
                eulerRotation.z: 90
                scale: Qt.vector3d(0.1, room.w - 0.3, 0.1)
                materials: PrincipledMaterial { baseColor: "#8b939e"; roughness: 0.35; metalness: 0.5 }
            }
            Box { visible: !room.chamber; cx: room.u0 + room.w / 2; cy: 0.04; cz: room.v0 + 0.36; sx: room.w - 0.8; sy: 0.08; sz: 0.2; colour: "#5a5f66" }
            // The name of the network, painted on the ground before its room
            Model {
                source: "#Rectangle"
                position: Qt.vector3d((room.u0 + 1.3) * view.s, 1, (room.v0 + room.d + 0.3) * view.s)
                eulerRotation.x: -90
                scale: Qt.vector3d(2.4, 0.4, 1)
                castsShadows: false
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    alphaMode: PrincipledMaterial.Blend
                    baseColorMap: Texture {
                        sourceItem: Item {
                            width: 480; height: 80
                            Text { anchors.verticalCenter: parent.verticalCenter; text: room.modelData.net; color: "#17191b"; font { family: ApStyle.sans; pixelSize: 58; bold: true; italic: true } }
                        }
                    }
                }
            }
        }
    }

    // The machines. One that restarts goes through the floor: a blue portal opens under it and
    // it drops in; the portal turns orange, and it is flung up out of it, upside down, turns
    // over in the air and lands on its feet where it stood. Its lamp is amber while it is away
    // and as long as it restarts, and it goes round again until it runs.
    Repeater3D {
        model: view.scene.boxes
        Node {
            id: machine
            required property var modelData
            readonly property string state: modelData.state
            readonly property real load: Math.min(1, ((modelData.asset.monitoring && modelData.asset.monitoring.cpu) || 0) / 100)
            readonly property bool ghost: state === "planned"
            readonly property var parts: view.scene.short(modelData.asset).split("-")
            readonly property bool restarting: ["restarting", "starting", "updating", "rebooting"].includes(modelData.asset.status || modelData.asset.state || "")
                || (!!ApStage.load && ApStage.load.kind === "restart" && (view.scene.find(ApStage.load.machine || "") || {}).asset?.title === modelData.asset.title)
            onRestartingChanged: if (restarting && !through.running && view.live) through.start()
            Component.onCompleted: if (restarting && view.live) through.start()
            /// How far it is below (or over) where it stands, and how far it has turned over
            property real drop: 0
            property real flip: 0
            property bool away: false
            position: Qt.vector3d((modelData.u + 0.5) * view.s, 0, (modelData.v + 0.5) * view.s)
            SequentialAnimation {
                id: through
                onFinished: if (machine.restarting && view.live) through.start(); else machine.away = false
                ScriptAction { script: { machine.away = true; machine.blue = true; view.scene.sounded("open") } }
                PauseAnimation { duration: 520 }
                // Down, as anything falls
                NumberAnimation { target: machine; property: "drop"; to: -1.2; duration: 630; easing.type: Easing.InQuad }
                ScriptAction { script: { machine.flip = 180; machine.blue = false; machine.orange = true; view.scene.sounded("open") } }
                PauseAnimation { duration: 440 }
                // Up out of orange as fast as it went in: it rises, turns over and comes down
                ParallelAnimation {
                    SequentialAnimation {
                        NumberAnimation { target: machine; property: "drop"; to: 0.32; duration: 690; easing.type: Easing.OutQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0; duration: 330; easing.type: Easing.InQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0.035; duration: 90; easing.type: Easing.OutQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0; duration: 90; easing.type: Easing.InQuad }
                    }
                    NumberAnimation { target: machine; property: "flip"; to: 360; duration: 1020; easing.type: Easing.InOutSine }
                    SequentialAnimation {
                        PauseAnimation { duration: 330 }
                        ScriptAction { script: machine.orange = false }
                    }
                }
                ScriptAction { script: { machine.flip = 0; view.scene.sounded("land") } }
                PauseAnimation { duration: 1400 }
            }
            // The two portals in the floor under it, long enough for it to pass; there only while
            // it is away
            property bool blue: false
            property bool orange: false
            Loader3D {
                asynchronous: true
                active: machine.away
                sourceComponent: Node {
                    ApPortal3D { eulerRotation.x: -90; size: 1.9 * view.s; open: machine.blue }
                    ApPortal3D { eulerRotation.x: -90; size: 1.9 * view.s; orange: true; open: machine.orange }
                }
            }
            // What it looks like, turned about its middle
            Node {
                y: (0.5 + machine.drop) * view.s
                eulerRotation.x: machine.flip
                Node {
                    y: -0.5 * view.s
            Box {
                cy: 0.5; sx: 0.92; sy: 1; sz: 0.92
                colour: machine.state === "down" ? "#ff9a55" : machine.state === "up" ? "#f4f5f7" : "#c9cdd3"
                glow: machine.state === "down" ? "#5a2400" : "#000000"
                seen: machine.ghost ? 0.22 : 1
                rough: 0.4
            }
            // The vent on its front, the bar of its load and its lamp on its side
            Box { visible: !machine.ghost; cy: 0.3; cz: 0.465; sx: 0.66; sy: 0.3; sz: 0.02; colour: "#3c4046" }
            Box { visible: !machine.ghost; cy: 0.78; cz: 0.465; sx: 0.66; sy: 0.05; sz: 0.02; colour: "#3c4046" }
            Box { visible: !machine.ghost; cx: 0.465; cy: 0.45; cz: 0.18; sx: 0.02; sy: 0.7; sz: 0.16; colour: "#30343a" }
            Box {
                visible: machine.state === "up"
                cx: 0.47; cy: 0.1 + 0.35 * Math.max(0.06, machine.load); cz: 0.18
                sx: 0.02; sy: 0.7 * Math.max(0.06, machine.load); sz: 0.12
                colour: machine.load > 0.85 ? "#ff8a3c" : view.cyan
                glow: machine.load > 0.85 ? "#ff8a3c" : view.cyan
            }
            Box {
                visible: !machine.ghost
                readonly property color lit: machine.away || machine.restarting ? "#ffa53c" : machine.state === "down" ? "#ff5a1a" : machine.state === "up" ? "#55e08a" : "#8a9099"
                cx: 0.47; cy: 0.88; cz: -0.22; sx: 0.02; sy: 0.06; sz: 0.06
                colour: lit
                glow: machine.away || machine.restarting ? "#ff9a1f" : machine.state === "down" ? "#ff5a1a" : machine.state === "up" ? "#2fae62" : "#000000"
            }
            // Its name on its top
            Model {
                source: "#Rectangle"
                position: Qt.vector3d(0, 100.6, 0)
                eulerRotation.x: -90
                scale: Qt.vector3d(0.9, 0.9, 1)
                castsShadows: false
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    alphaMode: PrincipledMaterial.Blend
                    opacity: machine.ghost ? 0.5 : 1
                    baseColorMap: Texture {
                        sourceItem: Item {
                            width: 192; height: 192
                            Text { x: 12; y: 26; width: 168; text: machine.parts[0] || ""; color: machine.state === "down" ? "#5a2000" : "#17191b"; font { family: ApStyle.sans; pixelSize: 70; bold: true; italic: true } fontSizeMode: Text.HorizontalFit }
                            Text { x: 14; y: 108; text: machine.parts.slice(1).join("-"); color: machine.state === "down" ? "#5a2000" : "#5a6068"; font { family: ApStyle.mono; pixelSize: 44 } }
                        }
                    }
                }
            }
            // It is down: a lamp over it
            Model {
                visible: machine.state === "down"
                source: "#Sphere"
                position: Qt.vector3d(0, 150, 0)
                scale: Qt.vector3d(0.2, 0.2, 0.2)
                materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; baseColor: "#ff6a1a" }
            }
            Box { visible: machine.state === "down"; cy: 1.25; sx: 0.03; sy: 0.4; sz: 0.03; colour: "#4b4f54" }
                }
            }
        }
    }

    // The streets between the rows: lines, people who walk, barrels
    Repeater3D {
        // One street behind every row but the first
        model: Math.max(1, view.plan.rows - 1)
        Node {
            id: street
            required property int index
            readonly property real z0: index * (view.scene.deep + view.scene.street) + view.scene.deep
            Box { cx: view.plan.maxU / 2 - 0.3; cy: 0.005; cz: street.z0 + 0.2; sx: view.plan.maxU - 0.4; sy: 0.01; sz: 0.07; colour: "#e8c53f" }
            Box { cx: view.plan.maxU / 2 - 0.3; cy: 0.005; cz: street.z0 + view.scene.street - 0.36; sx: view.plan.maxU - 0.4; sy: 0.01; sz: 0.07; colour: "#e8c53f" }
        }
    }
    // The staff: one employee in front of every room (ApPerson3D), who walks up and down before
    // it and stands about, and does what the people of the investment films do when something
    // happens, in this order:
    //   the stage marks a machine of    turns to it and points at it while the mark is up
    //   the room
    //   a machine of the room is down   goes in to it, throws up both arms, and stands before it,
    //                                   scratching its head or shrugging now and then, until it
    //                                   runs again
    //   the turret rides past           (along the conveyor) puts both hands up until it is by
    //   the conveyor runs               (along it) stops and watches it; the one nearest to its
    //                                   housing goes over to the mouth of it
    // Those rooms and their people stay as they are while the data changes, as long as there are
    // as many rooms.
    Repeater3D {
        id: staff
        // The test chamber has its own (ApPortalScene3D)
        model: view.plan.rooms.filter(r => !r.chamber).length
        ApPerson3D {
            id: worker
            required property int index
            readonly property var room: view.plan.rooms[index] || { u: 0, v: 0, w: 1, row: 0 }
            readonly property real s: view.s
            model: view.scene.humanModel
            tall: 1.15 * s
            live: view.live
            toCamera: 45
            facing: Qt.vector3d(-35.264, 45, 0)
            /// Where it walks: up and down the street before its room, from `a` to `b`
            readonly property real lane: room.v + view.scene.deep + 0.45 + 0.3 * (index % 2)
            readonly property real home: room.u + room.w * (0.3 + 0.4 * ((index * 7) % 3) / 2)
            readonly property real reach: (index % 2 ? -1 : 1) * (0.8 + (index % 3) * 0.7)
            readonly property bool byBelt: room.row === view.plan.rows - 1
            // Those along the conveyor turn back well before its end, so that nobody stands in
            // front of what goes over the roller into the hatch
            readonly property real shy: !byBelt ? 0 : Math.max(0, Math.max(home, home + reach) - (belt.len + 0.1 - 1.5))
            readonly property real a: home - shy
            readonly property real b: home - shy + reach
            function mine(box) { return !!box && box.u >= room.u && box.u < room.u + room.w && Math.abs(box.v - room.v - view.scene.pad) < 0.01 }
            /// What happens that concerns it
            readonly property var down: view.scene.boxes.find(x => x.state === "down" && mine(x)) || null
            readonly property var marked: { const f = ApStage.focus; const x = f ? view.scene.find(f.machine) : null; return mine(x) ? x : null }
            readonly property bool turret: byBelt && rider.visible && Math.abs(0.1 + rider.at[0] - position.x / s) < 1.3
            readonly property bool watching: byBelt && belt.runs
            /// The first of the people along the conveyor goes to the housing
            readonly property bool first: byBelt && view.plan.rooms.findIndex(r => r.row === room.row) === index
            readonly property string mode: marked ? "point" : down ? "down" : turret ? "hands" : watching ? "watch" : "about"
            onModeChanged: soon(plan)
            Component.onCompleted: {
                position = Qt.vector3d(a * s, 0, lane * s)
                heading = reach < 0 ? 180 : 0
                plan()
            }

            // Back to standing straight, if it is not
            function rest() {
                const p = [legLeft, legRight, armLeft, armRight, head, lean, lift * 100, fall]
                return p.some(v => Math.abs(v) > 0.5) ? [{ pose: stand, ms: 450 }] : []
            }
            // Out of its room onto the street, if it is in there
            function out() { return Math.abs(position.z - lane * s) > 2 ? [{ walk: [position.x, lane * s] }] : [] }
            function plan() {
                stop()
                if (mode === "down") {
                    const x = (down.u + 0.5) * s, z = (down.v + 1.4) * s
                    // Only who comes to it is alarmed; who is there already goes on fretting
                    if (Math.hypot(position.x - x, position.z - z) < 2)
                        run(rest().concat([{ turn: 180 }, { hold: 1500 }]), fret)
                    else
                        run(rest().concat(out(), [{ walk: [x, lane * s] }, { walk: [x, z] }, { turn: 180 },
                            { hold: 250 }, { pose: { armLeft: -150, armRight: 150 }, ms: 320, ease: "out" }, { hold: 900 },
                            { pose: stand, ms: 520 }, { hold: 2200 }]), fret)
                } else if (mode === "point") {
                    run(rest().concat([{ side: [(marked.u + 0.5) * s, (marked.v + 0.5) * s] }, { hold: 200 },
                        { pose: { armRight: 100 }, ms: 380, ease: "out" }, { hold: 1e9 }]))
                } else if (mode === "hands") {
                    run(rest().concat(out(), [{ turn: 0, ms: 300 }, { pose: { armLeft: -172, armRight: 172, head: -6 }, ms: 260, ease: "out" }, { hold: 1e9 }]))
                } else if (mode === "watch") {
                    const there = first ? [{ walk: [1.5 * s, lane * s] }] : []
                    run(rest().concat(out(), there, [{ turn: 0 }, { hold: 1e9 }]))
                } else
                    run(rest().concat(out()), about)
            }
            // Up and down the street, standing a while at either end; now and then it looks
            // out of the picture or into its room meanwhile
            function about() {
                if (mode !== "about") return
                const x = Math.abs(position.x - a * s) < Math.abs(position.x - b * s) ? b : a
                const look = Math.random()
                const idle = look < 0.25 ? [{ turn: 45 }, { hold: 1600 + Math.random() * 1400 }]
                    : look < 0.4 ? [{ turn: 180 }, { hold: 1400 + Math.random() * 1200 }] : []
                run([{ walk: [x * s, lane * s] }, { hold: 900 + Math.random() * 1400 }].concat(idle, [{ hold: 600 + Math.random() * 1200 }]), about)
            }
            // Before its machine that is down: it scratches its head, or turns round to whoever
            // looks and shrugs, and back to the machine
            function fret() {
                if (mode !== "down") return
                const turn = Math.random() < 0.35
                run((turn ? [{ turn: 45 }, { pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }, { hold: 1300 },
                        { pose: stand, ms: 420 }, { hold: 500 }, { turn: 180 }]
                    : [{ pose: { armRight: 165, head: 10 }, ms: 520 }, { hold: 1500 }, { pose: stand, ms: 480 }])
                    .concat([{ hold: 3500 + Math.random() * 3000 }]), fret)
            }
        }
    }
    // The test chamber, where the portals show what loads (ApPortalScene3D), with the round door
    // in its left wall that opens while someone logs in, and the button GLaDOS presses to start
    // what loads
    ApPortalScene3D {
        id: chambered
        readonly property var room: view.scene.chamber || { u: -100, v: 0, w: view.scene.chamberW }
        readonly property var wanted: ApStage.load
        /// The door's opening: where it is along the left wall, half its width and its height
        readonly property real doorHalf: 0.62
        readonly property real doorHigh: 1.46
        visible: view.scene.chamber !== null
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
        kind: !wanted || (wanted.kind === "restart" && view.scene.find(wanted.machine || "")) ? "" : (wanted.kind || "start")
        onSounded: name => view.scene.sounded(name)
        onMoved: (kind, size) => view.scene.moved(kind, size)
        ApPropModel3D {
            dir: view.scene.propsDir
            name: "roundDoor"
            metre: 0.57 * view.s
            position: Qt.vector3d(-view.wall / 2 * view.s, 0, chambered.doorZ * view.s)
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
            metre: 0.6 * view.s
            position: Qt.vector3d(0.62 * view.s, 0, 1.95 * view.s)
            eulerRotation.y: 45
            property real pressed: 0
            pose: ({ button: -0.0394 * pressed })
            SequentialAnimation {
                id: press
                NumberAnimation { target: pedestal; property: "pressed"; to: 1; duration: 110; easing.type: Easing.OutCubic }
                PauseAnimation { duration: 160 }
                NumberAnimation { target: pedestal; property: "pressed"; to: 0; duration: 340; easing.type: Easing.InOutCubic }
            }
        }
        onWantedChanged: if (wanted && view.live) { press.restart(); view.scene.sounded("press") }
    }
    Repeater3D {
        model: 5
        Barrel {
            required property int index
            cx: view.plan.maxU - 1.1 - (index % 3) * 0.5 - (index > 2 ? 0.25 : 0)
            cz: view.scene.deep + 0.62 + (index > 2 ? 0.46 : 0)
        }
    }

    // The conveyor before the house. It stands still and empty; while something loads (a
    // machine restarts, GLaDOS thinks) it runs and crates come out of the housing at its start,
    // one after another. Now and then it runs for a turret that rides past. Whatever reaches the
    // end goes over the last roller, tips and falls into the hatch past it, which is open as
    // long as things arrive. Everything on the belt moves with `run`, so nothing on it is faster
    // or slower than the belt; when the load is done the belt runs until it is empty.
    Node {
        id: belt
        readonly property real len: view.plan.maxU - 1.35
        readonly property real z0: view.plan.maxV - view.scene.belt / 2 - 0.1
        /// How fast the belt runs, in sides of a machine a second: as unhurried as a real conveyor
        readonly property real speed: 0.4
        /// The height of the belt and the radius of its rollers
        readonly property real top: 0.29
        readonly property real roller: 0.145
        /// The shaft of the hatch, inside its walls: along the belt from just past its end
        /// roller (a0, a1), and across it (half of its width); and the same in the coordinates
        /// of the house with its walls, for the base around it
        readonly property real a0: len + 0.02
        readonly property real a1: len + 1.1
        readonly property real half: 0.24
        readonly property real hole0: 0.1 + a0 - 0.01
        readonly property real hole1: 0.1 + a1 + 0.01
        readonly property real holeZ: half + 0.01
        readonly property bool runs: view.scene.busy || rider.on || carried > 0
        /// How far the belt has run, in sides of a machine
        property real run: 0
        FrameAnimation {
            running: belt.runs && view.live
            onTriggered: {
                belt.run += belt.speed * Math.min(frameTime, 0.1)
                // The falls are worked out a little in every frame, never more than one at once
                if (rider.work) {
                    rider.fell = rider.work(300)
                    if (rider.fell) rider.work = null
                } else if (belt.work) {
                    belt.fell = belt.work(300)
                    if (belt.fell) belt.work = null
                }
                belt.tend()
            }
        }
        onRunChanged: if (rider.pending) belt.go()
        position: Qt.vector3d(0.1 * view.s, 0, z0 * view.s)

        Box { cx: belt.len / 2; cy: 0.115; sx: belt.len; sy: 0.29; sz: 0.62; colour: "#4b4f54"; rough: 0.5 }
        Box { cx: belt.len / 2; cy: 0.275; sx: belt.len - 0.06; sy: 0.03; sz: 0.5; colour: "#25282c"; rough: 0.85 }
        // The slats of the belt, which run with it, evenly spaced so that none jumps when it
        // comes round again
        Repeater3D {
            id: slats
            readonly property real span: belt.len - 0.04
            model: Math.max(1, Math.round(span / 0.5))
            Box {
                required property int index
                cx: 0.02 + (index * slats.span / slats.count + belt.run) % slats.span
                cy: 0.293; sx: 0.04; sy: 0.006; sz: 0.5; colour: "#3b3f45"
            }
        }
        // The rollers at its ends, the belt's height across
        Repeater3D {
            model: 2
            Model {
                required property int index
                source: "#Cylinder"
                position: Qt.vector3d((index ? belt.len : 0) * view.s, belt.roller * view.s, 0)
                eulerRotation.x: 90
                scale: Qt.vector3d(belt.roller * 2, 0.6, belt.roller * 2)
                materials: PrincipledMaterial { baseColor: "#8b939e"; roughness: 0.35; metalness: 0.5 }
            }
        }
        // The housing over its start, out of which comes what it carries: deep enough that
        // nothing waiting inside is seen through its mouth
        Node {
            id: housing
            readonly property real x0: -0.45
            readonly property real x1: 0.85
            readonly property real h: 1.2
            readonly property real w: 0.4
            Box { cx: (housing.x0 + housing.x1) / 2; cy: housing.h - 0.025; sx: housing.x1 - housing.x0; sy: 0.05; sz: housing.w * 2; colour: "#4b4f54" }
            Repeater3D {
                model: 2
                Box {
                    required property int index
                    cx: (housing.x0 + housing.x1) / 2; cy: (housing.h - 0.08) / 2; cz: (index ? 1 : -1) * (housing.w - 0.03)
                    sx: housing.x1 - housing.x0; sy: housing.h - 0.02; sz: 0.06
                    tu: sx / 0.85; tv: sy / 0.425
                }
            }
            Box { cx: housing.x0 + 0.03; cy: (housing.h - 0.05) / 2; sx: 0.06; sy: housing.h - 0.05; sz: housing.w * 2 - 0.12; colour: "#25282c" }
            // The dark inside, on the wall one looks at through the mouth
            Box { cx: (housing.x0 + housing.x1) / 2 - 0.01; cy: (housing.h - 0.05) / 2; cz: -housing.w + 0.065; sx: housing.x1 - housing.x0 - 0.04; sy: housing.h - 0.05; sz: 0.01; colour: "#25282c"; rough: 0.9 }
            // Its mouth, painted like every edge something comes over
            Box { cx: housing.x1 + 0.004; cy: housing.h - 0.07; sx: 0.008; sy: 0.04; sz: housing.w * 2 - 0.12; colour: "#e8c53f" }
            Repeater3D {
                model: 2
                Box {
                    required property int index
                    cx: housing.x1 + 0.004; cy: (housing.h - 0.05) / 2; cz: (index ? 1 : -1) * (housing.w - 0.08)
                    sx: 0.008; sy: housing.h - 0.05; sz: 0.04; colour: "#e8c53f"
                }
            }
        }
        // The crates. While something loads, one comes out of the housing every 1.9 of the belt,
        // and the turret keeps that distance too, so that it is down before the next arrives; each rides to the end and goes down the hatch the way
        // the turret does (`fall`, worked out once for all of them)
        readonly property real crate: 0.38
        /// Where a crate starts in the housing, and how far it is carried until its front is
        /// at the end of the belt
        readonly property real crateStart: 0
        readonly property real crateReach: len - 0.02 - crate / 2 - crateStart
        /// How many crates are on their way, and where the belt was when the last one set off
        property int carried: 0
        property real sent: -1e9
        property var fell: null
        property var work: null
        /// Nothing carried is near that place of the belt
        function clear(x) {
            for (let i = 0; i < crates.count; i++) {
                const c = crates.objectAt(i)
                if (c && !isNaN(c.from) && Math.abs(crateStart + run - c.from - x) < 1.0) return false
            }
            return true
        }
        /// Where a body is `t` seconds into a fall: [x, y, radians]
        function sample(f, t) {
            const p = f.path, i = t * 120, k = Math.min(p.length - 2, Math.floor(i)), w = Math.min(1, i - k)
            return [len + p[k][0] + (p[k + 1][0] - p[k][0]) * w, p[k][1] + (p[k + 1][1] - p[k][1]) * w, p[k][2] + (p[k + 1][2] - p[k][2]) * w]
        }
        // Every frame the belt runs: send the next crate, take back the ones that are gone, and
        // keep the hatch open while anything is less than four seconds from the end or still
        // falling
        function tend() {
            if (view.scene.busy && run - sent >= 1.9 && (isNaN(rider.from) || Math.abs(rider.at[0] - crateStart) >= 1.9)) {
                for (let i = 0; i < crates.count; i++) {
                    const c = crates.objectAt(i)
                    if (c && isNaN(c.from)) {
                        c.from = run
                        sent = run
                        carried += 1
                        if (!fell && !work) work = fall(crateBody())
                        break
                    }
                }
            }
            let wanted = rider.fell !== null && rider.since >= -4 && rider.since <= rider.fell.hidden + 0.3
            for (let i = 0; i < crates.count; i++) {
                const c = crates.objectAt(i)
                if (!c || isNaN(c.from)) continue
                if (fell && c.since > fell.hidden + 0.4) {
                    c.from = NaN
                    carried -= 1
                } else if (c.since >= -4) wanted = true
            }
            hatch.wanted = wanted
        }
        Repeater3D {
            id: crates
            model: Math.ceil(belt.len / 1.9) + 3
            Node {
                id: crate
                required property int index
                /// Where the belt was when it set off, or NaN while it waits in the housing
                property real from: NaN
                readonly property real since: isNaN(from) ? -1e9 : (belt.run - from - belt.crateReach) / belt.speed
                readonly property var at: isNaN(from) ? [0, 0, 0]
                    : !belt.fell || since <= 0 ? [belt.crateStart + belt.run - from, belt.top, 0] : belt.sample(belt.fell, since)
                visible: !isNaN(from) && (!belt.fell || since < belt.fell.hidden)
                position: Qt.vector3d(at[0] * view.s, at[1] * view.s, 0)
                eulerRotation.z: at[2] * 180 / Math.PI
                Box { cy: belt.crate / 2; sx: belt.crate; sy: belt.crate; sz: belt.crate; colour: crate.index % 3 === 1 ? "#d9dce1" : "#f4f5f7"; rough: 0.5 }
                Box { cy: belt.crate / 2; cz: belt.crate / 2 + 0.002; sx: 0.2; sy: 0.2; sz: 0.004; colour: crate.index % 3 === 1 ? view.cyan : "#ff8a3c" }
            }
        }
        // The hatch past the end of the belt: a shaft in the base, dark walls, a yellow edge and
        // two leaves hinged at its long sides that fall open into it before the turret comes
        // and are pushed shut after it
        Node {
            id: hatch
            readonly property real len: belt.a1 - belt.a0
            readonly property real deep: view.scene.baseH
            position: Qt.vector3d((belt.a0 + belt.a1) / 2 * view.s, 0, 0)
            /// Something is on its way down: the leaves fall open (and knock against the walls of
            /// the shaft); when nothing is any more, they are pushed shut, harder and harder, meet
            /// and spring back twice
            property bool wanted: false
            /// How far the leaves hang down, in degrees: 0 shut, 90 against the walls
            property real open: 0
            onWantedChanged: {
                if (wanted) {
                    ApStage.sound("hatch")
                    shutting.stop()
                    drop.duration = 450 * Math.sqrt(Math.max(0, 1 - open / 90))
                    opening.restart()
                } else {
                    opening.stop()
                    push.duration = 400 * Math.sqrt(Math.max(0, open / 90))
                    shutting.restart()
                }
            }
            SequentialAnimation {
                id: opening
                NumberAnimation { id: drop; target: hatch; property: "open"; to: 90; easing.type: Easing.InQuad }
                NumberAnimation { target: hatch; property: "open"; to: 82; duration: 150; easing.type: Easing.OutQuad }
                NumberAnimation { target: hatch; property: "open"; to: 90; duration: 150; easing.type: Easing.InQuad }
            }
            SequentialAnimation {
                id: shutting
                NumberAnimation { id: push; target: hatch; property: "open"; to: 0; easing.type: Easing.InQuad }
                ScriptAction { script: ApStage.sound("hatch") }
                NumberAnimation { target: hatch; property: "open"; to: 6; duration: 80; easing.type: Easing.OutQuad }
                NumberAnimation { target: hatch; property: "open"; to: 0; duration: 80; easing.type: Easing.InQuad }
                NumberAnimation { target: hatch; property: "open"; to: 1.5; duration: 50; easing.type: Easing.OutQuad }
                NumberAnimation { target: hatch; property: "open"; to: 0; duration: 50; easing.type: Easing.InQuad }
            }
            Repeater3D {
                model: 4
                Box {
                    required property int index
                    readonly property bool across: index < 2
                    cx: across ? (index ? 1 : -1) * (hatch.len / 2 + 0.005) : 0
                    cz: across ? 0 : (index === 3 ? 1 : -1) * (belt.half + 0.005)
                    cy: -0.03 - hatch.deep / 2
                    sx: across ? 0.01 : hatch.len + 0.02; sy: hatch.deep; sz: across ? belt.half * 2 : 0.01
                    colour: "#3a3e44"; rough: 0.9
                }
            }
            Box { cy: -0.035 - hatch.deep + 0.01; sx: hatch.len; sy: 0.01; sz: belt.half * 2; colour: "#0b0c0e"; rough: 1 }
            Repeater3D {
                model: 4
                Box {
                    required property int index
                    readonly property bool across: index < 2
                    cx: across ? (index ? 1 : -1) * (hatch.len / 2 + 0.03) : 0
                    cz: across ? 0 : (index === 3 ? 1 : -1) * (belt.half + 0.03)
                    cy: -0.028; sy: 0.004
                    sx: across ? 0.04 : hatch.len + 0.1; sz: across ? belt.half * 2 + 0.1 : 0.04
                    colour: "#e8c53f"
                }
            }
            Repeater3D {
                model: 2
                Node {
                    required property int index
                    readonly property real side: index ? 1 : -1
                    position: Qt.vector3d(0, -0.042 * view.s, side * belt.half * view.s)
                    eulerRotation.x: -side * hatch.open
                    Box { cy: 0.006; cz: -side * belt.half / 2; sx: hatch.len - 0.01; sy: 0.012; sz: belt.half - 0.004; colour: "#c9cdd3"; rough: 0.45 }
                    Box { cy: 0.0125; cz: -side * belt.half / 2; sx: hatch.len - 0.12; sy: 0.002; sz: 0.04; colour: "#2a2d31" }
                }
            }
        }
        // The turret that rides past. It comes out of the housing, looks around on the way and
        // opens its wings for a moment halfway, finds nobody and closes them again. At the end
        // the belt carries it over the last roller; how it tips and falls from there is
        // worked out once by `fall`.
        Node {
            id: rider
            /// Where the belt was when it set off, or NaN
            property real from: NaN
            /// It is to ride as soon as the place where it starts is free of crates
            property bool pending: false
            readonly property bool on: pending || !isNaN(from)
            /// How far it has been carried
            readonly property real d: isNaN(from) ? 0 : belt.run - from
            /// The height of its shell in sides of a machine, about the chest of a person, and
            /// what one unit of the figure is in them: the imported figure is 58.2 of its units
            /// from its feet to the top of its shell, its antenna 10 more
            readonly property real tall: 0.66
            readonly property real unit: tall / 58.2
            /// Where its feet start, inside the housing, and how far it is carried until its
            /// front feet are at the end of the belt, where `fall` takes over
            readonly property real start: -0.05
            readonly property real reach: belt.len - 0.02 - 24.8 * unit - start
            /// Seconds since `fall` took over (negative before)
            readonly property real since: on ? (d - reach) / belt.speed : -1e9
            /// The fall, once worked out: `path` and when it is out of sight (`hidden`); and
            /// while it is being worked out, what does that
            property var fell: null
            property var work: null
            /// Where its feet are and how far it has tipped forward: [x, y, radians]
            readonly property var at: !fell || since <= 0 ? [start + d, belt.top, 0] : belt.sample(fell, since)
            visible: !isNaN(from) && (!fell || since < fell.hidden)
            position: Qt.vector3d(at[0] * view.s, at[1] * view.s, 0)
            eulerRotation.z: at[2] * 180 / Math.PI

            // It is heard landing down there (the hatch makes its own sounds)
            property real was: -1e9
            onSinceChanged: {
                if (!fell || !on) return
                const t = since, was = rider.was
                rider.was = t
                const past = x => was < x && t >= x
                if (past(fell.hidden + 0.05)) view.scene.dropped()
                if (t >= fell.hidden + 1.3) Qt.callLater(() => { rider.from = NaN; rider.was = -1e9 })
            }

            // It looks about and nods as it goes, quieter near both ends of the belt, and stands
            // still for the last stretch, so that it reaches the end as `fall` has it
            readonly property real secs: d / belt.speed
            readonly property real calm: Math.max(0, Math.min(1, d / 1.0, (reach - d - 0.4) / 1.2))
            readonly property real look: 26 * Math.sin(secs * 2.1) * calm
            readonly property real nod: 7 * Math.sin(secs * 1.3 + 1.2) * calm
            property real wings: !isNaN(from) && Math.abs(secs - reach / belt.speed / 2) < 1.4 ? 1 : 0
            Behavior on wings { NumberAnimation { duration: 520; easing.type: Easing.OutBack; easing.overshoot: 1.4 } }
            readonly property var pose: [look, nod, wings]
            onPoseChanged: {
                const r = turret.rest
                // A figure without these parts (ApertureAssets/import.sh names them) only rides
                if (!r || !turret.item) return
                turret.item.yaw.rotation = r.yaw.times(Quaternion.fromEulerAngles(0, look, 0))
                turret.item.pitch.rotation = r.pitch.times(Quaternion.fromEulerAngles(nod, 0, 0))
                turret.item.wingL.x = r.left - 7.2 * wings
                turret.item.wingR.x = r.right + 7.2 * wings
            }
            Loader3D {
                asynchronous: true
                id: turret
                eulerRotation.y: 90
                source: view.scene.turretModel
                active: view.scene.turretModel !== ""
                // The figure's own units to the house's: its root scales them by 0.0229358
                readonly property real size: rider.unit * view.s / 0.0229358
                scale: Qt.vector3d(size, size, size)
                /// How its parts stand when nothing moves them
                property var rest: null
                onLoaded: {
                    if (!item.yaw || !item.pitch || !item.wingL || !item.wingR) return
                    const copy = q => Qt.quaternion(q.scalar, q.x, q.y, q.z)
                    rest = { yaw: copy(item.yaw.rotation), pitch: copy(item.pitch.rotation), left: item.wingL.x, right: item.wingR.x }
                }
            }
        }

        // How the turret goes over the end, worked out once: a rigid body in the plane along
        // the belt, its outline as the figure stands seen from the side (forward is +x, in
        // units of the figure from between its feet), carried by the belt and the roller with
        // friction, tipping as its weight passes the roller, falling under gravity into the
        // shaft and bumping its walls. The path is in 1/120 s from when its front feet reach
        // the end, x from the end of the belt; `hidden` is when the rims of the shaft hide all
        // of it, or its bottom: then it is gone. It is worked out a little in every frame,
        // while the turret rides: what this returns takes a number of steps and gives the
        // result once there is one.
        function turretBody() {
            const out = [[24.8, 0.1], [20.4, 6.8], [17.1, 15.8], [14.0, 18.6], [12.5, 19.4], [7.2, 16.9], [2.5, 17.9], [-1.0, 22.6],
                [-8.5, 24.6], [-12.0, 31.9], [-16.1, 27.0], [-20.4, 6.2], [-21.9, 1.0], [-22.9, 0.8], [-22.4, 8.8], [-17.9, 27.2],
                [-19.6, 28.5], [-18.1, 31.0], [-12.8, 34.1], [-7.2, 34.6], [-4.6, 35.8], [-4.1, 43.5], [-2.6, 50.0], [2.4, 57.5],
                [2.5, 68.6], [2.9, 57.8], [6.2, 58.4], [10.6, 55.2], [14.9, 43.0], [14.9, 30.8], [13.4, 24.2], [11.1, 21.8],
                [17.2, 21.1], [20.6, 19.0], [21.1, 17.8], [19.1, 16.5]]
            // Its weight sits in its shell, which turns like an ellipse of these half axes
            const u = rider.unit
            return { out: out.map(q => [q[0] * u, q[1] * u]), cx: 5 * u, cy: 36 * u, inertia: (10.5 * 10.5 + 21 * 21) / 4 * u * u,
                front: 24.8 * u, wide: 14.2 * u }
        }
        function crateBody() {
            const h = crate / 2
            return { out: [[-h, 0], [h, 0], [h, crate], [-h, crate]], cx: 0, cy: h, inertia: crate * crate / 6, front: h, wide: h }
        }
        function fall(body) {
            const cx = body.cx, cy = body.cy, inertia = body.inertia, out = body.out
            const pts = []
            for (let i = 0; i < out.length; i++) {
                const a = out[i], b = out[(i + 1) % out.length]
                const n = Math.max(1, Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 0.03))
                for (let k = 0; k < n; k++)
                    pts.push([a[0] + (b[0] - a[0]) * k / n - cx, a[1] + (b[1] - a[1]) * k / n - cy])
            }
            // Gravity in sides of a machine (a person is about 1.3 of them), the belt, the shaft
            const g = 7, v = belt.speed, top = belt.top, r = belt.roller
            const h0 = belt.a0 - belt.len, h1 = belt.a1 - belt.len, floor = -0.03, bottom = floor - view.scene.baseH + 0.01
            const kN = 6000, cN = 40, mu = 0.8, dt = 2e-4
            // How far it reaches to either side, for what the rims hide
            const wide = body.wide
            let X = -0.02 - body.front + cx, Y = top + cy, VX = v, VY = 0, A = 0, W = 0
            const path = []
            let t = 0, next = 0, done = false
            return function (steps) {
                for (let i = 0; i < steps && !done; i++) {
                    if (t >= next - 1e-9) {
                        const c = Math.cos(A), s = Math.sin(A)
                        path.push([X - cx * c + cy * s, Y - cx * s - cy * c, A])
                        next += 1 / 120
                        // Out of sight: every point below the bottom, or behind a near rim
                        let seen = false
                        for (const q of pts) {
                            const x = X + q[0] * c - q[1] * s, y = Y + q[0] * s + q[1] * c, up = floor - y
                            if (y >= bottom && (y >= floor || (x + up < h1 && up < belt.half + wide))) { seen = true; break }
                        }
                        if (!seen || t > 3) { done = true; break }
                    }
                    let FX = 0, FY = -g, TQ = 0
                    const c = Math.cos(A), s = Math.sin(A)
                    for (const q of pts) {
                        const rx = q[0] * c - q[1] * s, ry = q[0] * s + q[1] * c, px = X + rx, py = Y + ry
                        // How deep the point is in what it touches, the way out, and how that moves
                        let d = 0, nx = 0, ny = 0, sx = 0, sy = 0
                        if (px <= 0 && py <= top && py >= 0) { d = top - py; ny = 1; sx = v }
                        const ox = px, oy = py - r, dist = Math.hypot(ox, oy)
                        if (dist < r && r - dist > d) { d = r - dist; nx = ox / dist; ny = oy / dist; sx = v * ny; sy = -v * nx }
                        if (py <= floor && (px <= h0 || px >= h1)) {
                            const up = floor - py, side = px <= h0 ? h0 - px : px - h1
                            if (Math.min(up, side) > d) {
                                d = Math.min(up, side); sx = sy = 0
                                nx = up < side ? 0 : (px <= h0 ? 1 : -1); ny = up < side ? 1 : 0
                            }
                        }
                        if (d <= 0) continue
                        const vx = VX - W * ry - sx, vy = VY + W * rx - sy, vn = vx * nx + vy * ny
                        const fn = Math.max(0, kN * d - cN * vn)
                        const tx = vx - vn * nx, ty = vy - vn * ny, tv = Math.hypot(tx, ty)
                        const ft = tv > 1e-9 ? -mu * fn * Math.min(1, tv / 0.02) / tv : 0
                        const fx = fn * nx + ft * tx, fy = fn * ny + ft * ty
                        FX += fx; FY += fy; TQ += rx * fy - ry * fx
                    }
                    VX += FX * dt; VY += FY * dt; W += TQ / inertia * dt
                    X += VX * dt; Y += VY * dt; A += W * dt
                    t += dt
                }
                return done ? { path: path, hidden: (path.length - 1) / 120 } : null
            }
        }
        /// The turret rides now, unless it already does
        function ride() {
            if (rider.on || view.scene.turretModel === "") return
            if (!rider.fell && !rider.work) rider.work = fall(turretBody())
            rider.pending = true
            go()
        }
        function go() {
            if (!rider.pending || !clear(rider.start)) return
            rider.was = -1e9
            rider.from = run
            rider.pending = false
        }
        Timer {
            // Somewhere between four and twelve minutes
            interval: 240000 + Math.random() * 480000
            running: view.live && view.scene.turretModel !== ""
            repeat: true
            onTriggered: { interval = 240000 + Math.random() * 480000; belt.ride() }
        }
        Connections {
            target: view.scene
            function onRideNow() { belt.ride() }
        }
    }
}
