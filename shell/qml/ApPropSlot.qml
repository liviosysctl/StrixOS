// The place of a small picture (ApProp3D) in a note: its ghost (ApGhost) while it is still
// coming, then the picture, which comes in over it. It is loaded once the sheet stands and its
// turn has come (ApStage.wave), and the pictures of the notes one after the other (`turn`), so
// that they are never made in the same frame. Qt Quick 3D may be missing: then the place stays
// empty, and the note stands alone.
//   ApPropSlot { kind: "rail"; fits: room > 70; turn: 1 }      its picture is `item`, once `ready`
import QtQuick

Item {
    id: slot

    property string kind: "machine"
    /// There is room for it
    property bool fits: true
    property int turn: 0
    readonly property bool ready: loader.status === Loader.Ready && loader.item !== null
    readonly property var item: ready ? loader.item : null
    /// It has come in as far as that a leader may point at it
    readonly property bool stands: ready && loader.opacity > 0.5

    readonly property bool due: fits && ApStage.wave >= 4
    property bool called: false
    onDueChanged: if (!due) called = false
    Timer { interval: 1 + 130 * slot.turn; running: slot.due && !slot.called; onTriggered: slot.called = true }
    onCalledChanged: called ? loader.setSource(Qt.resolvedUrl("ApProp3D.qml"), { kind: slot.kind }) : loader.setSource("")

    visible: fits
    Loader {
        id: loader
        anchors.fill: parent
        asynchronous: true
        opacity: slot.ready ? 1 : 0
        scale: slot.ready ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: ApStyle.ms(420); easing.type: Easing.OutCubic } }
    }
    ApGhost { anchors.fill: parent; waiting: slot.fits && !slot.ready }
}
