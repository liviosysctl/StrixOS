// A picture in three dimensions in a note of the slide, lit as the building in its middle is
// (ApScene3D), so that what stands around the building is of the same make. It carries what the
// note says:
//   machine  the three parts of this machine lifted apart (processor, memory, disk), each with
//            a row of lamps that says how full it is; the fan turns with the load, as many
//            bars of memory are lit as are in use, the disk shows its full part as a sector
//   door     the way out of the to-dos: a corridor with a box for every open to-do, a dotted
//            path, a door, and someone on the way to it
//   rail     the day: a rail from morning to night, every appointment a block on it as long
//            as it lasts, and someone standing where it is now
// The people are the employees of the building (ApPerson3D).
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
    /// What the picture takes of its world across and up, where its middle is, and from where
    /// it is seen
    readonly property var frame: kind === "machine" ? { w: 215, h: 312, at: Qt.vector3d(0, 92, 0), turn: Qt.vector3d(-35.264, 45, 0) }
        : kind === "door" ? { w: 446, h: 168, at: Qt.vector3d(0, 40, 0), turn: Qt.vector3d(-17, -12, 0) }
        : kind === "rail" ? { w: 446, h: 150, at: Qt.vector3d(0, 34, 0), turn: Qt.vector3d(-17, -12, 0) }
        : { w: 126, h: 126, at: Qt.vector3d(0, 0, 0), turn: Qt.vector3d(-9, 24, 0) }
    /// Pixels for one unit of its world
    readonly property real k: Math.max(0.05, Math.min(width / frame.w, height / frame.h))
    /// Where a place of its world lies in the picture
    function project(p) {
        const pitch = frame.turn.x * Math.PI / 180, yaw = frame.turn.y * Math.PI / 180
        const d = Qt.vector3d(p.x - frame.at.x, p.y - frame.at.y, p.z - frame.at.z)
        const right = d.x * Math.cos(yaw) - d.z * Math.sin(yaw)
        const up = d.x * Math.sin(pitch) * Math.sin(yaw) + d.y * Math.cos(pitch) + d.z * Math.sin(pitch) * Math.cos(yaw)
        return Qt.point(width / 2 + right * k, height / 2 - up * k)
    }
    /// machine: where a corner of a part lies in the picture (0 processor, 1 memory, 2 disk;
    /// the right one, or with a side of -1 the left one), for the leader to what is written
    /// beside it
    function corner(i, side) { const s = side || 1; return project(Qt.vector3d(55 * s, [216, 108, 0][i] + 4, -45 * s)) }
    /// machine: where it stands on its piece of floor
    readonly property point foot: project(Qt.vector3d(0, -20, 65))
    /// rail: where an hour lies along it in its world, and in the picture under its front edge
    function along(h) { return -210 + Math.max(0, Math.min(1, (h - dayFrom) / Math.max(1, dayTo - dayFrom))) * 420 }
    function hourAt(h) { return project(Qt.vector3d(along(h), -6, 26)) }
    /// rail: how high the block of an appointment stands (what is over lies low, what runs
    /// stands highest), and where the middle of its top lies in the picture
    function blockHigh(b) { return b.to <= hour ? 7 : b.from <= hour ? 44 : 30 }
    function blockTop(b) {
        const x0 = along(b.from), x1 = Math.max(x0 + 8, along(b.to))
        return project(Qt.vector3d((x0 + x1) / 2, blockHigh(b) + 3, -3))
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
        position: prop.frame.at
        eulerRotation: prop.frame.turn
        OrthographicCamera {
            id: cam
            z: 3000
            horizontalMagnification: prop.k
            verticalMagnification: prop.k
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

    // A part: a plain box (or what `source` names), in units of the picture
    component Part: Model {
        id: part
        property color colour: "#eef0f3"
        property color glow: "#000000"
        property real rough: 0.6
        /// Its sides in units, for a box
        property vector3d size: Qt.vector3d(100, 100, 100)
        source: "#Cube"
        scale: Qt.vector3d(size.x / 100, size.y / 100, size.z / 100)
        materials: PrincipledMaterial {
            baseColor: part.colour
            roughness: part.rough
            metalness: 0
            emissiveFactor: Qt.vector3d(part.glow.r, part.glow.g, part.glow.b)
        }
    }
    // A piece of wall or floor in the white tiles of the house
    component Tiled: Model {
        id: tiled
        property vector3d size: Qt.vector3d(100, 100, 100)
        property real tu: 1
        property real tv: 1
        source: "#Cube"
        scale: Qt.vector3d(size.x / 100, size.y / 100, size.z / 100)
        materials: PrincipledMaterial {
            baseColor: "#ffffff"
            baseColorMap: Texture {
                sourceItem: Rectangle { width: 96; height: 96; color: "#fbfbfc"; border.width: 2; border.color: "#c3c7cd" }
                scaleU: tiled.tu
                scaleV: tiled.tv
                tilingModeHorizontal: Texture.Repeat
                tilingModeVertical: Texture.Repeat
                generateMipmaps: true
                mipFilter: Texture.Linear
            }
            roughness: 0.6
            metalness: 0
        }
    }
    // The row of lamps on a part of the machine: as many are lit as it is full
    component Level: Node {
        id: level
        property real share: 0
        readonly property int lit: Math.max(share > 0.01 ? 1 : 0, Math.round(share * 8))
        readonly property color tint: share >= 0.85 ? prop.hot : prop.cyan
        Repeater3D {
            model: 8
            Part {
                required property int index
                readonly property bool on: index < level.lit
                position: Qt.vector3d(47, 5.5, 31.5 - index * 9)
                size: Qt.vector3d(7, 3, 6.4)
                colour: on ? level.tint : "#b4b9c0"
                glow: on ? Qt.rgba(level.tint.r * 0.7, level.tint.g * 0.7, level.tint.b * 0.7, 1) : "#000000"
                rough: 0.3
                castsShadows: false
            }
        }
    }
    // A part of the machine: a pale board on a dark rim, with the dotted lines along which it
    // was lifted off the one below
    component Board: Node {
        id: board
        property bool lifted: true
        property real share: 0
        Part { size: Qt.vector3d(110, 8, 90); colour: board.share >= 0.85 ? "#ffe3cf" : "#f1f2f5" }
        Part { y: -5; size: Qt.vector3d(114, 3, 94); colour: prop.dark }
        Level { share: board.share }
        Repeater3D {
            model: board.lifted ? [Qt.point(55, 45), Qt.point(55, -45), Qt.point(-55, 45)] : []
            Node {
                id: line
                required property var modelData
                Repeater3D {
                    model: 8
                    Part {
                        required property int index
                        position: Qt.vector3d(line.modelData.x, -14 - index * 11, line.modelData.y)
                        size: Qt.vector3d(3, 3, 3)
                        colour: prop.cyan
                        glow: Qt.rgba(prop.cyan.r * 0.5, prop.cyan.g * 0.5, prop.cyan.b * 0.5, 1)
                        castsShadows: false
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ This machine
    Loader3D {
        asynchronous: true
        active: prop.kind === "machine"
        sourceComponent: Node {
            // The piece of floor it stands over
            Part { y: -22; size: Qt.vector3d(150, 4, 130); colour: "#dfe2e8"; castsShadows: false }
            // The disk: a platter that spins, its hub, and the arm over it
            Board {
                lifted: false
                share: prop.shares[2] || 0
                Part { source: "#Cylinder"; position: Qt.vector3d(-10, 7, 0); scale: Qt.vector3d(0.72, 0.05, 0.72); colour: "#d3d7dd"; rough: 0.22 }
                // How much of it is full, as a sector of the platter
                Model {
                    source: "#Rectangle"
                    position: Qt.vector3d(-10, 9.7, 0)
                    eulerRotation.x: -90
                    scale: Qt.vector3d(0.7, 0.7, 1)
                    castsShadows: false
                    materials: PrincipledMaterial {
                        lighting: PrincipledMaterial.NoLighting
                        alphaMode: PrincipledMaterial.Blend
                        baseColorMap: Texture {
                            sourceItem: Canvas {
                                id: sector
                                width: 256; height: 256
                                readonly property real share: Math.max(0, Math.min(1, prop.shares[2] || 0))
                                readonly property color tint: share >= 0.85 ? prop.hot : prop.cyan
                                onShareChanged: requestPaint()
                                onPaint: {
                                    const c = getContext("2d")
                                    c.reset()
                                    c.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.82)
                                    c.beginPath()
                                    c.moveTo(128, 128)
                                    c.arc(128, 128, 124, -Math.PI / 2, -Math.PI / 2 + share * 2 * Math.PI, false)
                                    c.closePath()
                                    c.fill()
                                }
                            }
                        }
                    }
                }
                Node {
                    position: Qt.vector3d(-10, 10, 0)
                    NumberAnimation on eulerRotation.y { running: prop.live && prop.kind === "machine"; from: 0; to: -360; duration: 2600; loops: Animation.Infinite }
                    Part { position: Qt.vector3d(17, 0, 0); size: Qt.vector3d(26, 0.8, 3); colour: "#8d939b"; castsShadows: false }
                    Part { position: Qt.vector3d(-20, 0, 9); size: Qt.vector3d(12, 0.8, 3); colour: "#aab0b8"; castsShadows: false }
                }
                Part { source: "#Cylinder"; position: Qt.vector3d(-10, 10, 0); scale: Qt.vector3d(0.18, 0.05, 0.18); colour: prop.dark }
                Node {
                    position: Qt.vector3d(30, 11, 30)
                    eulerRotation.y: 38
                    Part { position: Qt.vector3d(-19, 0, 0); size: Qt.vector3d(40, 2.5, 5); colour: "#5a5f66" }
                }
                Part { source: "#Cylinder"; position: Qt.vector3d(30, 9, 30); scale: Qt.vector3d(0.11, 0.08, 0.11); colour: prop.dark }
            }
            // The memory: eight bars in their sockets; as many are lit as are in use
            Board {
                id: memory
                y: 108
                share: prop.shares[1] || 0
                readonly property int lit: Math.max(share > 0.01 ? 1 : 0, Math.round(share * 8))
                readonly property color tint: share >= 0.85 ? prop.hot : prop.cyan
                Repeater3D {
                    model: 8
                    Node {
                        id: bar
                        required property int index
                        readonly property bool on: index < memory.lit
                        position: Qt.vector3d(-10, 4, 31.5 - index * 9)
                        Part { y: 1.5; size: Qt.vector3d(80, 3, 6); colour: prop.dark }
                        Part { y: 11; size: Qt.vector3d(74, 16, 3); colour: "#2f3338"; rough: 0.45 }
                        Part {
                            y: 20; size: Qt.vector3d(74, 2.4, 3.4)
                            colour: bar.on ? memory.tint : "#c9cdd3"
                            glow: bar.on ? Qt.rgba(memory.tint.r * 0.75, memory.tint.g * 0.75, memory.tint.b * 0.75, 1) : "#000000"
                            castsShadows: false
                        }
                    }
                }
            }
            // The processor: its socket, the cooler with its ribs, and the fan on top, which
            // turns the faster the more it has to do
            Board {
                y: 216
                share: prop.shares[0] || 0
                Part { position: Qt.vector3d(-10, 6, 0); size: Qt.vector3d(58, 4, 58); colour: prop.dark }
                Repeater3D {
                    model: 7
                    Part {
                        required property int index
                        position: Qt.vector3d(-10, 17, -21 + index * 7)
                        size: Qt.vector3d(48, 18, 3)
                        colour: (prop.shares[0] || 0) >= 0.85 ? "#ffc9a3" : "#cfd3d9"
                        rough: 0.3
                    }
                }
                Part { source: "#Cylinder"; position: Qt.vector3d(-10, 28.5, 0); scale: Qt.vector3d(0.46, 0.05, 0.46); colour: "#2f3338" }
                Node {
                    position: Qt.vector3d(-10, 32, 0)
                    NumberAnimation on eulerRotation.y {
                        running: prop.live && prop.kind === "machine"
                        from: 0
                        to: 360
                        duration: 2600 - 2000 * Math.min(1, prop.shares[0] || 0)
                        loops: Animation.Infinite
                    }
                    Repeater3D {
                        model: 3
                        Part {
                            required property int index
                            eulerRotation.y: index * 60
                            size: Qt.vector3d(40, 1.4, 9)
                            colour: "#e3e6ea"
                            castsShadows: false
                        }
                    }
                    Part { source: "#Cylinder"; scale: Qt.vector3d(0.12, 0.04, 0.12); colour: prop.cyan; glow: Qt.rgba(prop.cyan.r * 0.5, prop.cyan.g * 0.5, prop.cyan.b * 0.5, 1) }
                }
            }
        }
    }

    // ------------------------------------------------------------------ The way out
    Loader3D {
        asynchronous: true
        active: prop.kind === "door"
        sourceComponent: Node {
            id: way
            /// Where the box nearest to the door stands
            readonly property real lastBox: 100
            // The floor, the wall behind it with its dark top, and the opening of the door
            Tiled { position: Qt.vector3d(0, -4, 0); size: Qt.vector3d(430, 8, 80); tu: 10; tv: 2 }
            Tiled { position: Qt.vector3d(-47.5, 48, -44); size: Qt.vector3d(335, 96, 8); tu: 8; tv: 2 }
            Tiled { position: Qt.vector3d(193.5, 48, -44); size: Qt.vector3d(43, 96, 8); tu: 1; tv: 2 }
            Part { position: Qt.vector3d(146, 90, -44); size: Qt.vector3d(52, 12, 8); colour: "#f4f5f7" }
            Part { position: Qt.vector3d(0, 98.5, -44); size: Qt.vector3d(434, 5, 12); colour: "#4b4f54" }
            Part { position: Qt.vector3d(146, 42, -49); size: Qt.vector3d(52, 84, 2); colour: "#1b1e22"; rough: 1; castsShadows: false }
            Part { position: Qt.vector3d(120.5, 42, -39.5); size: Qt.vector3d(3, 84, 3); colour: prop.dark }
            Part { position: Qt.vector3d(171.5, 42, -39.5); size: Qt.vector3d(3, 84, 3); colour: prop.dark }
            Part { position: Qt.vector3d(146, 85, -39.5); size: Qt.vector3d(54, 3, 3); colour: prop.dark }
            // Its leaf stands open into the corridor
            Node {
                position: Qt.vector3d(172, 0, -38)
                eulerRotation.y: 48
                Part { position: Qt.vector3d(-25, 41, 0); size: Qt.vector3d(50, 82, 3); colour: "#e9ebee" }
                Part { position: Qt.vector3d(-44, 40, 2.2); size: Qt.vector3d(4, 4, 2); colour: prop.dark }
            }
            // The sign over it: lit green when nothing is left to do
            Part {
                position: Qt.vector3d(146, 90.5, -39)
                size: Qt.vector3d(30, 7, 2)
                readonly property color lit: prop.open === 0 && prop.manned ? ApStyle.lamp : prop.cyan
                colour: lit
                glow: Qt.rgba(lit.r * 0.8, lit.g * 0.8, lit.b * 0.8, 1)
                castsShadows: false
            }
            // The dotted path: along the corridor and in at the door
            Repeater3D {
                model: 28
                Part {
                    required property int index
                    readonly property bool turned: index >= 24
                    position: turned ? Qt.vector3d(146, 0.7, 12 - (index - 23) * 11) : Qt.vector3d(-200 + index * 14.4, 0.7, 12)
                    size: Qt.vector3d(6, 1.4, 6)
                    colour: prop.cyan
                    glow: Qt.rgba(prop.cyan.r * 0.45, prop.cyan.g * 0.45, prop.cyan.b * 0.45, 1)
                    castsShadows: false
                }
            }
            // A box for every open to-do (up to eight), with its number, in a row that ends
            // before the door: they drop in when the slide comes up, and the first one, which
            // is next, wears a lit band. When one is done, the last is lifted out of the
            // picture and the others move up to the door; when one comes, it drops in.
            Repeater3D {
                model: 8
                Node {
                    id: crate
                    required property int index
                    readonly property bool wanted: index < Math.min(8, prop.open)
                    property real fall: 1
                    // Where it stands in the row; a box that leaves stays where it was
                    readonly property real target: way.lastBox - 37 * (Math.min(8, prop.open) - 1 - index)
                    property real along: target
                    onTargetChanged: if (wanted) along = target
                    Behavior on along { enabled: crate.fall < 0.5; NumberAnimation { duration: 700; easing.type: Easing.InOutCubic } }
                    position: Qt.vector3d(along, fall * 90, -21)
                    visible: wanted || lift.running
                    readonly property bool live: prop.live
                    onLiveChanged: if (live && wanted) drop.restart(); else if (!live) { drop.stop(); lift.stop(); crate.fall = 1 }
                    onWantedChanged: {
                        if (!live) return
                        if (wanted) { drop.stop(); lift.stop(); crate.fall = 1; along = target; drop.restart() }
                        else { drop.stop(); lift.restart() }
                    }
                    Component.onCompleted: if (live && wanted) drop.restart()
                    SequentialAnimation {
                        id: drop
                        PauseAnimation { duration: 250 + crate.index * 110 }
                        NumberAnimation { target: crate; property: "fall"; to: 0; duration: 420; easing.type: Easing.OutBounce }
                    }
                    NumberAnimation { id: lift; target: crate; property: "fall"; to: 2.4; duration: 650; easing.type: Easing.InQuad }
                    Part { y: 1.5; size: Qt.vector3d(30, 3, 30); colour: prop.dark }
                    Part { y: 16; size: Qt.vector3d(27, 26, 27); colour: "#f6f7f9"; rough: 0.5 }
                    Part {
                        y: 27.6; size: Qt.vector3d(27.6, 3, 27.6)
                        colour: crate.index === 0 ? prop.cyan : "#c9cdd3"
                        glow: crate.index === 0 ? Qt.rgba(prop.cyan.r * 0.7, prop.cyan.g * 0.7, prop.cyan.b * 0.7, 1) : "#000000"
                        castsShadows: false
                    }
                    Model {
                        source: "#Rectangle"
                        position: Qt.vector3d(0, 14.5, 13.7)
                        scale: Qt.vector3d(0.22, 0.22, 1)
                        castsShadows: false
                        materials: PrincipledMaterial {
                            alphaMode: PrincipledMaterial.Blend
                            baseColorMap: Texture {
                                sourceItem: Item {
                                    width: 96; height: 96
                                    Text {
                                        anchors.centerIn: parent
                                        text: crate.index + 1
                                        color: "#141618"
                                        font { family: ApStyle.sans; pixelSize: 78; weight: Font.Black; italic: true }
                                    }
                                }
                            }
                            roughness: 0.6
                        }
                    }
                }
            }
            // Who is on the way out (ApPerson3D): before the first of the boxes, which stand
            // between them and the door, so that every to-do done brings them a box nearer;
            // with none left they go to the door, turn round and throw up their arms, and while
            // nobody is signed in they stand halfway and shrug. Meanwhile they stand still and
            // now and then turn towards the door and back.
            ApPerson3D {
                id: walker
                readonly property real spot: !prop.manned ? -52 : prop.open === 0 ? 146 : way.lastBox - 37 * (Math.min(8, prop.open) - 1) - 34
                readonly property string mood: !prop.manned ? "shrug" : prop.open === 0 ? "out" : "wait"
                model: prop.figure
                tall: 62
                live: prop.live
                toCamera: prop.frame.turn.y
                facing: prop.frame.turn
                heading: prop.frame.turn.y
                onSpotChanged: soon(plan)
                onMoodChanged: soon(plan)
                function plan() {
                    stop()
                    const rest = [{ pose: stand, ms: 400 }]
                    const go = Math.abs(position.x - spot) > 2 ? [{ walk: [spot, 12] }] : []
                    if (mood === "out")
                        run(rest.concat(go, [{ turn: toCamera }, { hold: 200 }, { pose: { armLeft: -150, armRight: 150 }, ms: 320, ease: "out" }, { hold: 1e9 }]))
                    else if (mood === "shrug")
                        run(rest.concat(go, [{ turn: toCamera }, { pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }, { hold: 1e9 }]))
                    else
                        run(rest.concat(go, [{ turn: toCamera }]), idle)
                }
                function idle() {
                    if (mood !== "wait") return
                    run([{ hold: 5000 + Math.random() * 5000 }, { turn: toCamera + 62 }, { hold: 1800 + Math.random() * 1200 }, { turn: toCamera }], idle)
                }
                Component.onCompleted: {
                    position = Qt.vector3d(spot, 0, 12)
                    plan()
                }
            }
        }
    }

    // ------------------------------------------------------------------ The day
    Loader3D {
        asynchronous: true
        active: prop.kind === "rail"
        sourceComponent: Node {
            id: rail
            // The rail: a dark bed, a pale top, a stud at every hour (a higher one at every third)
            Part { position: Qt.vector3d(0, -5, 0); size: Qt.vector3d(436, 6, 50); colour: "#4b4f54"; rough: 0.5 }
            Part { position: Qt.vector3d(0, -1, 0); size: Qt.vector3d(428, 2, 42); colour: "#eceef1"; rough: 0.55 }
            Repeater3D {
                model: Math.max(0, Math.round(prop.dayTo - prop.dayFrom) + 1)
                Part {
                    required property int index
                    readonly property bool tall: (prop.dayFrom + index) % 3 === 0
                    position: Qt.vector3d(prop.along(prop.dayFrom + index), tall ? 3 : 1.5, 23.5)
                    size: Qt.vector3d(2.4, tall ? 8 : 5, 3)
                    colour: prop.dark
                    castsShadows: false
                }
            }
            // What is over lies low and pale, what runs stands high and lit, what comes waits
            Repeater3D {
                model: prop.blocks
                Node {
                    id: block
                    required property var modelData
                    readonly property real x0: prop.along(modelData.from)
                    readonly property real x1: Math.max(x0 + 8, prop.along(modelData.to))
                    readonly property bool over: modelData.to <= prop.hour
                    readonly property bool runs: modelData.from <= prop.hour && modelData.to > prop.hour
                    property real high: prop.blockHigh(modelData)
                    Behavior on high { NumberAnimation { duration: 700; easing.type: Easing.OutBack } }
                    position: Qt.vector3d((x0 + x1) / 2, 0, -3)
                    Part { y: block.high / 2; size: Qt.vector3d(block.x1 - block.x0 - 2, block.high, 30); colour: block.over ? "#d9dce1" : "#f6f7f9"; rough: 0.5 }
                    Part {
                        y: block.high + 1.2
                        size: Qt.vector3d(block.x1 - block.x0 - 2, 2.4, 30)
                        colour: block.over ? "#c3c7cd" : prop.cyan
                        glow: block.runs ? Qt.rgba(prop.cyan.r * 0.8, prop.cyan.g * 0.8, prop.cyan.b * 0.8, 1) : "#000000"
                        castsShadows: false
                    }
                }
            }
            // Now: a dotted line across the rail, and who stands there
            Repeater3D {
                model: 5
                Part {
                    required property int index
                    position: Qt.vector3d(prop.along(prop.hour), 0.9, -18 + index * 9)
                    size: Qt.vector3d(3.4, 1.4, 4.6)
                    colour: prop.hot
                    glow: Qt.rgba(prop.hot.r * 0.6, prop.hot.g * 0.6, prop.hot.b * 0.6, 1)
                    castsShadows: false
                }
            }
            // Who stands at now (ApPerson3D): they walk on with the hour, a few steps whenever
            // it has got that far ahead of them, and stand still meanwhile; now and then they
            // turn round to the next appointment and back. While nobody is signed in they shrug.
            ApPerson3D {
                id: keeper
                readonly property real spot: prop.along(prop.hour)
                readonly property var next: prop.blocks.find(b => b.from > prop.hour) || null
                visible: prop.hour >= prop.dayFrom && prop.hour <= prop.dayTo
                model: prop.figure
                tall: 55
                live: prop.live
                toCamera: prop.frame.turn.y
                facing: prop.frame.turn
                heading: prop.frame.turn.y
                onSpotChanged: if (Math.abs(spot - position.x) > 8 && !busyWalking) soon(plan)
                property bool busyWalking: false
                Connections { target: prop; function onMannedChanged() { keeper.soon(keeper.plan) } }
                function plan() {
                    stop()
                    // Marked as walking at once, so that the hour, which moves on meanwhile, does not plan it again
                    busyWalking = Math.abs(position.x - spot) > 2
                    const go = busyWalking ? [{ walk: [spot, 17] }, { call: () => busyWalking = false }] : []
                    if (!prop.manned)
                        run([{ pose: stand, ms: 400 }].concat(go, [{ turn: toCamera }, { pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }, { hold: 1e9 }]))
                    else
                        run([{ pose: stand, ms: 400 }].concat(go, [{ turn: toCamera }]), idle)
                }
                function idle() {
                    if (!prop.manned) return
                    const look = next ? [{ face: [(prop.along(next.from) + prop.along(next.to)) / 2, -3] }, { hold: 1600 + Math.random() * 1000 }, { turn: toCamera }] : []
                    run([{ hold: 6000 + Math.random() * 5000 }].concat(look), idle)
                }
                Component.onCompleted: {
                    position = Qt.vector3d(spot, 0, 17)
                    plan()
                }
            }
        }
    }
}
