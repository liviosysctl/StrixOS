// Brings the pictures of an imported figure in without a stall. Qt Quick 3D reads the file of a
// texture when it first draws it, on the thread that draws: a figure with eight pictures of
// 1024 × 1024 stops the whole sheet for a tenth of a second, and again every time the sheet
// opens. Here the pictures are read by Image, which does that on a thread of its own, and are
// given to the textures of the figure when all of them are there. Keep the figure unseen until
// `ready`.
// With `plain` the figure keeps only its colours, with one roughness for all of it. Every kind of
// material (which maps it has) is a shader of its own, and Qt compiles it while it draws, a
// twentieth of a second for each: what stands small in the building is all of one kind.
//   Loader3D { id: it; visible: maps.ready; … }
//   ApSoftMaps { id: maps; figure: it.item; file: it.source; plain: true }
import QtQuick

Instantiator {
    id: soft

    /// The figure (a Node as balsam makes it), or null
    property var figure: null
    /// The file it comes from: its pictures are named from there
    property string file: ""
    property bool plain: false
    /// The most pixels a picture has across
    property int most: 1024
    /// The textures have their pictures (or there are none to wait for)
    property bool ready: false

    readonly property var kinds: ["baseColorMap", "normalMap", "metalnessMap", "roughnessMap", "emissiveMap", "occlusionMap", "opacityMap",
        "specularMap", "specularReflectionMap", "heightMap", "clearcoatMap", "clearcoatRoughnessMap", "clearcoatNormalMap", "transmissionMap", "thicknessMap"]
    /// Every material of the figure, once
    function materialsOf(node, found) {
        if (node.materials !== undefined)
            for (let i = 0; i < node.materials.length; i++) if (found.indexOf(node.materials[i]) < 0) found.push(node.materials[i])
        for (let i = 0; i < node.children.length; i++) materialsOf(node.children[i], found)
        return found
    }
    /// Takes all but its colours from a material. Its maps say between nothing and all of the
    /// numbers beside them: about what the props' maps have on average stands for them
    function strip(m) {
        if (m.roughnessMap) m.roughness = 0.5 * m.roughness
        if (m.metalnessMap) m.metalness = 0.12 * m.metalness
        if (m.emissiveMap) m.emissiveFactor = Qt.vector3d(0, 0, 0)
        for (const kind of kinds) if (kind !== "baseColorMap" && m[kind]) m[kind] = null
    }
    /// Every texture with a file that a part of the figure is painted with, once
    function texturesOf(materials) {
        const found = []
        for (const m of materials) for (const kind of kinds) {
            const t = m[kind]
            if (t && String(t.source) !== "" && !t.sourceItem && found.indexOf(t) < 0) found.push(t)
        }
        return found
    }
    function whole(named) { return /^[a-z]+:/.test(named) ? named : file.replace(/[^/]*$/, "") + named }
    onFigureChanged: {
        ready = false
        const materials = figure ? materialsOf(figure, []) : []
        if (plain) for (const m of materials) strip(m)
        // The file as it is named now: a texture that has its picture has none any more
        model = texturesOf(materials).map(t => ({ texture: t, file: whole(String(t.source)) }))
        settle()
    }
    model: []
    onCountChanged: Qt.callLater(settle)
    delegate: Image {
        required property var modelData
        source: modelData.file
        asynchronous: true
        mipmap: true
        sourceSize: Qt.size(soft.most, soft.most)
        onStatusChanged: Qt.callLater(soft.settle)
    }
    /// All read: the textures take them. One that cannot be read stays with its file
    function settle() {
        // While this itself is only being made, its pictures are not there yet either
        if (!soft || !soft.figure || soft.ready || soft.count !== soft.model.length) return
        for (let i = 0; i < soft.count; i++) {
            const p = soft.objectAt(i)
            if (!p || p.status === Image.Loading || p.status === Image.Null) return
        }
        for (let i = 0; i < soft.count; i++) {
            const p = soft.objectAt(i)
            if (p.status !== Image.Ready) continue
            const t = p.modelData.texture
            // An item's picture has its first line at the other end than a file's. Qt turns it by
            // itself, but not where the texture was drawn from its file before: so said here
            t.autoOrientation = false
            t.flipV = !t.flipV
            t.source = ""
            t.sourceItem = p
        }
        soft.ready = true
    }
}
