// Names painted on the building: all of them in one picture (an atlas, one cell for each) and on
// one mesh, so that forty names cost as much as one. Each says what is written and on which face:
//   { word: "CI", number: "01", face: [corners as ApMesh3D takes them], ink: "#…", soft: "#…", seen: 1 }
// `cell` is the size of such a face in sides of a machine; `sharp` the pixels the picture gets
// for one side: about twice what the screen shows of it, so that the letters are smooth and
// still crisp.
import QtQuick
import QtQuick3D

ApMesh3D {
    id: names

    property var labels: []
    property size cell: Qt.size(1, 1)
    property real sharp: 128
    /// The size of the letters, in sides of a machine (a label may say its own as `letters`); a word
    /// too wide for its cell is made smaller
    property real letters: 0.36

    readonly property int across: Math.max(1, Math.round(Math.sqrt(labels.length * cell.height / cell.width)))
    readonly property int down: Math.max(1, Math.ceil(labels.length / across))
    readonly property real wide: Math.ceil(cell.width * sharp)
    readonly property real high: Math.ceil(cell.height * sharp)
    parts: labels.map((l, i) => {
        const x = i % across, y = Math.floor(i / across)
        return { face: l.face, uv: [x / across, y / down, (x + 1) / across, (y + 1) / down], colour: Qt.rgba(1, 1, 1, l.seen === undefined ? 1 : l.seen) }
    })
    castsShadows: false
    receivesShadows: false
    materials: PrincipledMaterial {
        lighting: PrincipledMaterial.NoLighting
        alphaMode: PrincipledMaterial.Blend
        baseColorMap: Texture {
            generateMipmaps: true
            mipFilter: Texture.Linear
            sourceItem: Item {
                width: names.across * names.wide
                height: names.down * names.high
                Repeater {
                    model: names.labels
                    Item {
                        id: one
                        required property var modelData
                        required property int index
                        x: (index % names.across) * names.wide
                        y: Math.floor(index / names.across) * names.high
                        width: names.wide
                        height: names.high
                        clip: true
                        readonly property real letters: names.sharp * (modelData.letters || names.letters)
                        Text {
                            id: word
                            x: names.sharp * 0.06
                            y: one.modelData.number ? one.height * 0.04 : (one.height - height) / 2
                            width: one.width - 2 * x
                            text: one.modelData.word
                            color: one.modelData.ink
                            fontSizeMode: Text.HorizontalFit
                            font { family: ApStyle.sans; pixelSize: one.letters; bold: true; italic: true }
                        }
                        Text {
                            x: word.x
                            y: word.y + one.letters * 0.95
                            visible: text !== ""
                            text: one.modelData.number || ""
                            color: one.modelData.soft || one.modelData.ink
                            font { family: ApStyle.sans; pixelSize: one.letters * 0.8; italic: true }
                        }
                    }
                }
            }
        }
    }
}
