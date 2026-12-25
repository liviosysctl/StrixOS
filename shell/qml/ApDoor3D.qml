// The way out of the to-dos, for the note about them (ApProp3D): a corridor in the white tiles
// of the house with a box for every open to-do, a dotted path, the door at its end, and someone
// (ApPerson3D) on the way to it. What stands still is a mesh or two (ApBlocks3D); only the
// boxes and the person are things of their own.
import QtQuick
import QtQuick3D

Node {
    id: way

    /// The picture it stands in (ApProp3D)
    required property var picture
    readonly property string dark: String(picture.dark)
    readonly property string cyan: String(picture.cyan)
    /// The boxes there are, and where the one nearest to the door stands
    readonly property int boxes: Math.min(8, picture.open)
    readonly property real lastBox: 100

    // The floor, and the wall behind it on both sides of the opening, tile by tile
    ApBlocks3D {
        look: PrincipledMaterial {
            baseColorMap: Texture {
                sourceItem: Rectangle { width: 96; height: 96; color: "#fbfbfc"; border.width: 2; border.color: "#c3c7cd" }
                tilingModeHorizontal: Texture.Repeat
                tilingModeVertical: Texture.Repeat
                generateMipmaps: true
                mipFilter: Texture.Linear
            }
            roughness: 0.6
            metalness: 0
        }
        parts: [
            { at: [0, -4, 0], size: [430, 8, 80], tile: [43, 40], colour: "#ffffff" },
            { at: [-47.5, 48, -44], size: [335, 96, 8], tile: [43, 48], colour: "#ffffff" },
            { at: [193.5, 48, -44], size: [43, 96, 8], tile: [43, 48], colour: "#ffffff" }
        ]
    }
    // The dark top of the wall, the lintel, the opening in its frame, and the leaf, which
    // stands open into the corridor
    ApBlocks3D {
        parts: [
            { at: [146, 90, -44], size: [52, 12, 8], colour: "#f4f5f7" },
            { at: [0, 98.5, -44], size: [434, 5, 12], colour: "#4b4f54" },
            { at: [146, 42, -49], size: [52, 84, 2], colour: "#1b1e22" },
            { at: [120.5, 42, -39.5], size: [3, 84, 3], colour: way.dark },
            { at: [171.5, 42, -39.5], size: [3, 84, 3], colour: way.dark },
            { at: [146, 85, -39.5], size: [54, 3, 3], colour: way.dark },
            { at: [147, 41, -38], size: [50, 82, 3], turn: 48, pivot: [172, -38], colour: "#e9ebee" },
            { at: [128, 40, -35.8], size: [4, 4, 2], turn: 48, pivot: [172, -38], colour: way.dark }
        ]
    }
    // The dotted path: along the corridor and in at the door
    ApBlocks3D {
        castsShadows: false
        glow: Qt.darker(way.picture.cyan, 2.2)
        parts: {
            const out = []
            for (let i = 0; i < 28; i++) out.push({ at: i >= 24 ? [146, 0.7, 12 - (i - 23) * 11] : [-200 + i * 14.4, 0.7, 12], size: [6, 1.4, 6], colour: way.cyan })
            return out
        }
    }
    // The sign over the door: lit green when nothing is left to do
    ApBlocks3D {
        readonly property color lit: way.picture.open === 0 && way.picture.manned ? ApStyle.lamp : way.picture.cyan
        castsShadows: false
        glow: Qt.darker(lit, 1.25)
        parts: [{ at: [146, 90.5, -39], size: [30, 7, 2], colour: String(lit) }]
    }

    // The numbers of the boxes, side by side in one picture; the boxes share it
    PrincipledMaterial {
        id: numbered
        baseColorMap: Texture {
            sourceItem: Row {
                Repeater {
                    model: 8
                    Rectangle {
                        required property int index
                        // As fine as the picture shows it, in two steps
                        width: way.picture.view.k > 3 ? 256 : 108
                        height: width * 26 / 27
                        Text {
                            anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: parent.height * 0.04 }
                            text: parent.index + 1
                            color: "#141618"
                            font { family: ApStyle.sans; pixelSize: Math.max(1, parent.width * 0.66); weight: Font.Black; italic: true }
                        }
                    }
                }
            }
            generateMipmaps: true
            mipFilter: Texture.Linear
        }
        roughness: 0.5
        metalness: 0
    }
    // A box for every open to-do (up to eight), with its number, in a row that ends before the
    // door: they drop in when the slide comes up, and the first one, which is next, wears a lit
    // band. When one is done, the last is lifted out of the picture and the others move up to
    // the door; when one comes, it drops in.
    Repeater3D {
        model: 8
        Node {
            id: crate
            required property int index
            readonly property bool wanted: index < way.boxes
            property real fall: 1
            // Where it stands in the row; a box that leaves stays where it was
            readonly property real target: way.lastBox - 37 * (way.boxes - 1 - index)
            property real along: target
            onTargetChanged: if (wanted) along = target
            Behavior on along { enabled: crate.fall < 0.5; NumberAnimation { duration: ApStyle.ms(700); easing.type: Easing.InOutCubic } }
            position: Qt.vector3d(along, fall * 90, -21)
            visible: wanted || lift.running
            readonly property bool live: way.picture.live
            onLiveChanged: if (live && wanted) drop.restart(); else if (!live) { drop.stop(); lift.stop(); crate.fall = 1 }
            onWantedChanged: {
                if (!live) return
                if (wanted) { drop.stop(); lift.stop(); crate.fall = 1; along = target; drop.restart() }
                else { drop.stop(); lift.restart() }
            }
            Component.onCompleted: if (live && wanted) drop.restart()
            SequentialAnimation {
                id: drop
                PauseAnimation { duration: ApStyle.ms(250 + crate.index * 110) }
                NumberAnimation { target: crate; property: "fall"; to: 0; duration: ApStyle.ms(420); easing.type: Easing.OutBounce }
            }
            NumberAnimation { id: lift; target: crate; property: "fall"; to: 2.4; duration: ApStyle.ms(650); easing.type: Easing.InQuad }
            ApBlocks3D {
                look: numbered
                parts: {
                    const first = crate.index === 0 ? [] : [{ at: [0, 27.6, 0], size: [27.6, 3, 27.6], colour: "#c9cdd3" }]
                    return [{ at: [0, 1.5, 0], size: [30, 3, 30], colour: way.dark },
                        { at: [0, 16, 0], size: [27, 26, 27], colour: "#f6f7f9", cell: [crate.index / 8, 0, (crate.index + 1) / 8, 1] }].concat(first)
                }
            }
            ApBlocks3D {
                castsShadows: false
                glow: Qt.darker(way.picture.cyan, 1.4)
                parts: crate.index === 0 ? [{ at: [0, 27.6, 0], size: [27.6, 3, 27.6], colour: way.cyan }] : []
            }
        }
    }

    // Who is on the way out: before the first of the boxes, which stand between them and the
    // door, so that every to-do done brings them a box nearer; with none left they go to the
    // door, turn round and throw up their arms, and while nobody is signed in they stand
    // halfway and shrug. Meanwhile they stand still and now and then turn towards the door and
    // back.
    ApPerson3D {
        id: walker
        readonly property real spot: !way.picture.manned ? -52 : way.picture.open === 0 ? 146 : way.lastBox - 37 * (way.boxes - 1) - 34
        readonly property string mood: !way.picture.manned ? "shrug" : way.picture.open === 0 ? "out" : "wait"
        model: way.picture.figure
        tall: 62
        live: way.picture.live
        toCamera: way.picture.view.frame.turn.y
        facing: way.picture.view.frame.turn
        heading: way.picture.view.frame.turn.y
        onSpotChanged: soon(plan)
        onMoodChanged: soon(plan)
        function plan() {
            stop()
            const rest = [{ pose: stand, ms: 400 }]
            const go = Math.abs(position.x - spot) > 2 ? [{ walk: [spot, 12] }] : []
            if (mood === "out")
                run(rest.concat(go, [{ turn: toCamera }, { hold: 200 }, { pose: { armLeft: -150, armRight: 150 }, ms: 320, ease: "out" }]))
            else if (mood === "shrug")
                run(rest.concat(go, [{ turn: toCamera }, { pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }]))
            else
                run(rest.concat(go, [{ turn: toCamera }]))
        }
        // Between two looks nothing asks for a frame: the wait is a timer's, not a step's
        Timer {
            running: walker.live && !ApStyle.calm && !walker.busy && walker.mood === "wait"
            interval: 5000 + Math.random() * 5000
            onTriggered: {
                interval = 5000 + Math.random() * 5000
                walker.run([{ turn: walker.toCamera + 62 }, { hold: 1800 + Math.random() * 1200 }, { turn: walker.toCamera }])
            }
        }
        Component.onCompleted: {
            position = Qt.vector3d(spot, 0, 12)
            plan()
        }
    }
}
