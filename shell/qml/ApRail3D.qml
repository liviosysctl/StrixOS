// The day as a rail, for the note about it (ApProp3D): a rail from morning to night with a stud
// at every hour, every appointment a block on it as long as it lasts, and someone (ApPerson3D)
// standing where it is now. What is over lies low and pale, what runs stands high and lit, what
// comes waits. Appointments that lie over one another stand side by side.
import QtQuick
import QtQuick3D

Node {
    id: rail

    /// The picture it stands in (ApProp3D)
    required property var picture

    // The rail: a dark bed, a pale top, a stud at every hour (a higher one at every third)
    ApBlocks3D {
        parts: {
            const out = [{ at: [0, -5, 0], size: [436, 6, 50], colour: "#4b4f54" }, { at: [0, -1, 0], size: [428, 2, 42], colour: "#eceef1" }]
            for (let h = rail.picture.dayFrom; h <= rail.picture.dayTo; h++) {
                const tall = h % 3 === 0
                out.push({ at: [rail.picture.view.along(h), tall ? 3 : 1.5, 23.5], size: [2.4, tall ? 8 : 5, 3], colour: String(rail.picture.dark) })
            }
            return out
        }
    }
    Repeater3D {
        model: rail.picture.view.laid
        Node {
            id: block
            required property var modelData
            readonly property real wide: modelData.x1 - modelData.x0 - 2
            readonly property bool over: modelData.to <= rail.picture.hour
            readonly property bool runs: modelData.from <= rail.picture.hour && !over
            property real high: rail.picture.view.blockHigh(modelData)
            Behavior on high { NumberAnimation { duration: ApStyle.ms(700); easing.type: Easing.OutBack } }
            position: Qt.vector3d((modelData.x0 + modelData.x1) / 2, 0, modelData.z)
            ApBlocks3D {
                scale.y: block.high
                parts: [{ at: [0, 0.5, 0], size: [block.wide, 1, block.modelData.deep], colour: block.over ? "#d9dce1" : "#f6f7f9" }]
            }
            ApBlocks3D {
                y: block.high
                castsShadows: false
                glow: block.runs ? Qt.darker(rail.picture.cyan, 1.25) : "#000000"
                parts: [{ at: [0, 1.2, 0], size: [block.wide, 2.4, block.modelData.deep], colour: block.over ? "#c3c7cd" : String(rail.picture.cyan) }]
            }
        }
    }
    // Now: a dotted line across the rail, in the blue of what happens now
    ApBlocks3D {
        x: rail.picture.view.along(rail.picture.hour)
        visible: keeper.visible
        castsShadows: false
        glow: Qt.darker(ApStyle.blue, 1.7)
        parts: [0, 1, 2, 3, 4].map(i => ({ at: [0, 0.9, -18 + i * 9], size: [3.4, 1.4, 4.6], colour: String(ApStyle.blue) }))
    }
    // Who stands at now: they walk on with the hour, a few steps whenever it has got that far
    // ahead of them, and stand still meanwhile; now and then they turn round to the next
    // appointment and back. While nobody is signed in they shrug.
    ApPerson3D {
        id: keeper
        readonly property real spot: rail.picture.view.along(rail.picture.hour)
        readonly property var next: rail.picture.view.laid.find(b => b.from > rail.picture.hour) || null
        readonly property bool manned: rail.picture.manned
        property bool busyWalking: false
        visible: rail.picture.hour >= rail.picture.dayFrom && rail.picture.hour <= rail.picture.dayTo
        model: rail.picture.figure
        tall: 55
        live: rail.picture.live
        toCamera: rail.picture.view.frame.turn.y
        facing: rail.picture.view.frame.turn
        heading: rail.picture.view.frame.turn.y
        onSpotChanged: if (Math.abs(spot - position.x) > 8 && !busyWalking) soon(plan)
        onMannedChanged: soon(plan)
        function plan() {
            stop()
            // Marked as walking at once, so that the hour, which moves on meanwhile, does not plan it again
            busyWalking = Math.abs(position.x - spot) > 2
            const go = busyWalking ? [{ walk: [spot, 17] }, { call: () => busyWalking = false }] : []
            const shrug = manned ? [] : [{ pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }]
            run([{ pose: stand, ms: 400 }].concat(go, [{ turn: toCamera }], shrug))
        }
        // Between two looks nothing asks for a frame: the wait is a timer's, not a step's
        Timer {
            running: keeper.live && !ApStyle.calm && !keeper.busy && keeper.manned && keeper.next !== null
            interval: 6000 + Math.random() * 5000
            onTriggered: {
                interval = 6000 + Math.random() * 5000
                keeper.run([{ face: [(keeper.next.x0 + keeper.next.x1) / 2, -3] }, { hold: 1600 + Math.random() * 1000 }, { turn: keeper.toCamera }])
            }
        }
        Component.onCompleted: {
            position = Qt.vector3d(spot, 0, 17)
            plan()
        }
    }
}
