// A card of smoked glass on the ground of the window Files, with what is put into it.
//   FilesCard { glass: ground; moved: grid.contentY; … }
// `moved` is anything that moves it without changing its own x and y: how far the page is scrolled.
import QtQuick
import Strix

Item {
    id: root

    property Item glass: null
    property real moved: 0

    property point at: { void moved; void x; void y; void width; return glass ? mapToItem(glass, 0, 0) : Qt.point(0, 0) }
    onAtChanged: shine.aim()

    ShaderEffect {
        anchors.fill: parent
        anchors.margins: -air
        visible: !!root.glass
        property real air: 48
        property Item soft: root.glass ? root.glass.soft : null
        property size size: Qt.size(width, height)
        property point at: root.at
        property size window: root.glass ? Qt.size(root.glass.width, root.glass.height) : Qt.size(1, 1)
        property real radius: Theme.radiusLg
        property color ground: Theme.background
        property color plate: Theme.surface
        property color light: Theme.light
        fragmentShader: Qt.resolvedUrl("filescard.frag.qsb")
    }
    Lit { id: shine; radius: Theme.radiusLg }
}
