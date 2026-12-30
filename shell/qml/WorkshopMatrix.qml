// The steps of a machine on a field of dots: done, on, failed, still to come.
import QtQuick
import Strix

ShaderEffect {
    id: root
    property int all: 1
    property int step: 0
    property bool on: false
    property bool stuck: false
    /// From one dot to the next
    property real pitch: 7.2

    property size size: Qt.size(width, height)
    property size count: Qt.size(Math.max(1, Math.floor(width / pitch)), Math.max(1, Math.round(height / pitch)))
    property real full: step / Math.max(1, all)
    property real next: on || stuck ? (step + 1) / all : full
    property real failed: stuck ? 1 : 0
    property real way: loop.way
    property color ink: Theme.light
    property color hot: Theme.accentText
    property color fault: Theme.error
    property color rest: Theme.text
    fragmentShader: Qt.resolvedUrl("workshopmatrix.frag.qsb")
    Loop { id: loop; running: root.on; duration: 2600; easing.type: Easing.Linear }
}
