// The eye of a core: the material ApCore3D gives the eye of the model, the shallow glass dome
// in the face of the core. It is built as the eyes of the cores in the game are: small lights
// deep behind the glass (eye/eye.frag), lit cells and bars that glow, a haze behind them, and
// the glass in front that mirrors the room. Every one of the staff has an eye of its own, so
// one knows who hangs there before a word is said:
//
//   ring      a honeycomb of cells with a bright ring and a hot middle      Wheatley
//   segments  eight blocks of lamps that turn around a hot hub              Anxiety
//   rays      forty bars of lamps from a dark hub to the rim                Anger
//   rings     three rings of blocks around a dark pupil with a lit rim      Morality
//   lens      a bright honeycomb behind six blades that open and close     Curiosity
//   dial      a hub of cells in a wreath of short bars                      Space
//   bar       a broad bar of square lamps with dark rows across             Adventure
//   disc      a plain disc of cells                                         anyone else
//
// `pupil` is how wide it is open (1 at rest), `lit` how bright (0 dark, 1 at rest, more while a
// word is loud), `spin` turns what can turn, in degrees; `time` (seconds) lets the cells
// shimmer.
//   Model { source: "…/eye_mesh.mesh"; materials: ApEye { design: "dial"; tint: "#ffd21f" } }
import QtQuick
import QtQuick3D

CustomMaterial {
    id: eye

    property string design: "disc"
    property color tint: "#ffb000"
    property real pupil: 1
    property real lit: 1
    property real spin: 0
    property real time: 0

    readonly property var designs: ["disc", "ring", "segments", "rays", "rings", "lens", "dial", "bar"]
    /// Which eye the shader draws (the place in `designs`)
    property real kind: Math.max(0, designs.indexOf(eye.design))

    shadingMode: CustomMaterial.Unshaded
    cullMode: Material.BackFaceCulling
    vertexShader: "eye/eye.vert"
    fragmentShader: "eye/eye.frag"
}
