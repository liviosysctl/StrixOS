// GLaDOS on Aperture's slide (ApSheet). With her figure (ApGlados: the model import.sh of
// ApertureAssets made) she hangs from above in three dimensions, comes down when the sheet opens,
// goes up while a detail lies over it, follows the pointer with body and head, looks to the field
// while you write and to one of the staff who speaks. She hangs before the slide: before the
// notes, the building, the cards and who hangs in the other corner. Her place on the grid is hers
// alone, but the picture of her has room far beyond it, so where she turns and leans she covers
// what stands there, and no edge cuts her off. Without the figure she is the lens of the design
// system, which leans a little to the pointer.
import QtQuick
import Aperture

Item {
    id: glados

    required property var sheet
    /// The QML file of her figure, or nothing
    property string model: ""
    /// Where the pointer is on the slide, and whether it is there
    property point pointerAt
    property bool pointerThere: false
    /// A point of the slide she watches instead (what she does by hand), or null
    property var watched: null
    /// One of the staff has the word: she looks up to where it hangs
    property bool listens: false
    /// The line to ask her has the keyboard
    property bool written: false
    /// She has something on her card
    property bool answers: false
    /// Something has to be decided
    property bool asks: false
    /// A detail lies over the slide: she is up and out of the picture
    property bool away: false
    signal tapped()

    readonly property bool figure: three.status === Loader.Ready && three.item !== null && three.item.ready
    /// A line of the stage is hers and is being said
    readonly property bool speaks: ApStage.speaking && ApStage.caption !== null && ApStage.caption.who === "glados"
    readonly property bool there: sheet.ap.open && !away
    readonly property real size: ApStyle.px(132)
    readonly property var region: sheet.region("glados")
    /// Where she is on the slide: with her figure from the ceiling down into her region, the lens
    /// at its upper left corner
    x: region.x
    y: figure ? 0 : region.y
    width: figure ? region.width : size
    height: figure ? region.y + region.height : size

    /// Where she looks, seen from her: -1 to 1 across, 0 at her height to 1 at the foot
    readonly property point look: {
        if (glados.listens) return Qt.point(1, 0.04)
        if (glados.watched) return glados.toward(glados.watched)
        if (!glados.pointerThere) return glados.written ? Qt.point(0.45, 0.25) : Qt.point(0, 0.3)
        return glados.toward(glados.pointerAt)
    }
    /// (never lower than `deepest`: the deeper she looks the lower her head hangs, and it would
    /// hang before her own words)
    readonly property real deepest: 0.68
    function toward(p) {
        return Qt.point(Math.max(-1, Math.min(1, (p.x - x - width / 2) / (sheet.width * 0.3))), deepest * Math.max(0, Math.min(1, (p.y - y - height * 0.6) / (sheet.height * 0.55))))
    }
    /// The lower end of her head on the slide, where the leader of her note ends
    readonly property point chin: {
        if (!glados.figure) return Qt.point(x + size * 0.5, y + size)
        const c = three.item.chin
        return c ? Qt.point(x + c.x, y + c.y) : Qt.point(x + width * 0.42, region.y + region.height * 0.67)
    }
    function nod() { if (glados.figure) three.item.nod(); else nodding.restart() }

    ApGhost { anchors.fill: parent; round: true; waiting: glados.model !== "" && three.status !== Loader.Error && !(glados.figure && three.item.whole) && glados.there }
    Loader {
        id: three
        anchors.fill: parent
        // Made over several frames, so the sheet keeps moving meanwhile
        asynchronous: true
        active: glados.model !== "" && ApStage.wave >= 1
        visible: glados.figure
        opacity: status === Loader.Ready ? 1 : 0
        scale: status === Loader.Ready ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: ApStyle.ms(420); easing.type: Easing.OutCubic } }
        // Qt Quick 3D may be missing: then this fails and the lens stays
        source: active ? Qt.resolvedUrl("ApGlados.qml") : ""
        onLoaded: item.model = glados.model
    }
    Binding { target: three.item; property: "lookX"; value: glados.look.x; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "lookY"; value: glados.look.y; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "down"; value: glados.there; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "mode"; value: glados.sheet.ap.thinking ? "thinking" : glados.answers || glados.speaks ? "speaking" : glados.listens ? "listening" : "idle"; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "roomLeft"; value: glados.x; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "roomRight"; value: glados.sheet.cells(0, 0, 6, 1).width - glados.width; when: three.status === Loader.Ready }
    Binding { target: three.item; property: "roomBottom"; value: glados.sheet.height - glados.height; when: three.status === Loader.Ready }
    // Her motors are heard
    Connections { target: three.item; ignoreUnknownSignals: true; function onMoved(kind, size) { ApMotors.moved("glados", kind, size, three.item.mode === "speaking") } }

    Item {
        id: lens
        // While her figure is still coming its ghost stands there instead
        visible: !glados.figure && (glados.model === "" || three.status === Loader.Error)
        opacity: glados.away ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(200) } }
        property real atX: glados.look.x * ApStyle.px(7)
        property real atY: (glados.look.y - 0.3) * ApStyle.px(7)
        property real nod: 0
        // Not a spring: one stands still for as long as its goal moves in every frame
        Behavior on atX { NumberAnimation { duration: ApStyle.ms(220); easing.type: Easing.OutCubic } }
        Behavior on atY { NumberAnimation { duration: ApStyle.ms(220); easing.type: Easing.OutCubic } }
        x: atX
        y: atY + nod
        width: glados.size
        height: glados.size
        rotation: atX * 0.9
        SequentialAnimation {
            id: nodding
            NumberAnimation { target: lens; property: "nod"; to: ApStyle.px(7); duration: ApStyle.ms(110); easing.type: Easing.OutQuad }
            NumberAnimation { target: lens; property: "nod"; to: 0; duration: ApStyle.ms(280); easing.type: Easing.OutBack }
        }
        Core {
            persona: "glados"
            size: glados.size
            mode: glados.sheet.ap.thinking ? "loading" : glados.answers || glados.speaks ? "speaking" : "idle"
            face: glados.asks ? "sceptical" : ""
            closed: !glados.sheet.ap.open
        }
    }
    // She is tapped above her note, which stands in the last row of her region
    Item {
        width: parent.width
        height: glados.figure ? glados.sheet.region("voice").y : parent.height
        enabled: glados.there
        TapHandler { onTapped: { glados.nod(); glados.tapped() } }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
}
