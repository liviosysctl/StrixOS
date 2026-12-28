// A card of smoked glass on the ground of the app, with a title and a line under it.
//   AppCard { glass: ground; title: "Processor"; note: "20 cores"; Gauge { … } }
// `moved` is anything that moves it without changing its own x and y: how far the page is scrolled.
import QtQuick
import Strix

Item {
    id: root

    property Item glass: null
    property real moved: 0
    property string title
    property string note
    /// The line under the title says that something is wrong
    property bool bad: false
    default property alias content: inside.data

    readonly property int pad: Theme.space4 + 2
    /// Where the title and its line end
    readonly property real head: title === "" ? pad : words.y + (note !== "" ? words.height : 0)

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
        fragmentShader: Qt.resolvedUrl("AppPane.frag.qsb")
    }
    Lit { id: shine; radius: Theme.radiusLg }
    Item { id: inside; anchors.fill: parent }
    Label { id: name; visible: text !== ""; x: root.pad; y: Theme.space4 - 1; width: parent.width - 2 * x; text: root.title; textStyle: "heading"; elide: Text.ElideRight }
    Label { id: words; visible: text !== ""; x: root.pad; y: name.y + name.height - 1; width: parent.width - 2 * x; text: root.note; textStyle: "caption"; color: root.bad ? Theme.error : Theme.textMuted; elide: Text.ElideRight }
}
