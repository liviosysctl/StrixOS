// The keys of Aperture's slide (ApSheet), stamped into the band of the bezel at the foot on the
// left, as the slides mark their frames: the lamp that says GLaDOS is on the line and the keys, in
// small spaced capitals of a light grey, faint until the pointer comes near them. While a detail
// is open its key closes the detail.
import QtQuick

Item {
    id: foot

    required property var ap
    /// A slide of its own lies over the slide
    property bool over: false
    readonly property bool detail: over
    signal back()
    readonly property bool near: footNear.hovered
    /// How wide the keys are together
    readonly property alias used: keys.width
    signal closeRequested()

    HoverHandler { id: footNear }
    Row {
        id: keys
        anchors.verticalCenter: parent.verticalCenter
        spacing: ApStyle.px(30)
        ApButton {
            stamp: true
            lamp: !foot.ap.signedIn ? "off" : foot.ap.thinking ? "now" : "on"
            text: !foot.ap.signedIn ? "GLaDOS signed out" : foot.ap.thinking ? "GLaDOS thinks" : "GLaDOS on the line"
        }
        // GLaDOS put a plate: say so, with the way back
        ApButton {
            visible: !!foot.ap.placed && !foot.detail
            stamp: true
            text: foot.ap.placed ? "Undo “" + foot.ap.placed.title + "”" : ""
            onClicked: { if (foot.ap.placed) foot.ap.removeTile("board-" + foot.ap.placed.id); foot.ap.placed = null }
        }
        // She added a key: which, and the way back
        ApButton {
            visible: !!foot.ap.addedKey && !foot.detail
            stamp: true
            text: foot.ap.addedKey ? "Undo key " + foot.ap.addedKey.keys + " “" + foot.ap.addedKey.title + "”" : ""
            onClicked: { if (foot.ap.addedKey) foot.ap.keyUndone(foot.ap.addedKey); foot.ap.addedKey = null }
        }
        // Arranging: what was taken away comes back here
        Repeater {
            model: foot.ap.editing ? foot.ap.fixedKinds.filter(k => foot.ap.saved.hidden.indexOf(k) >= 0) : []
            ApButton {
                required property string modelData
                stamp: true
                text: "Add " + foot.ap.kinds[modelData].title
                onClicked: foot.ap.addTile(modelData)
            }
        }
        ApButton { visible: foot.ap.editing; stamp: true; text: "As at first"; onClicked: { foot.ap.reset(); ApStage.sound("place") } }
        // Whatever was moved, by hand or by GLaDOS: one press puts it back on its cells
        ApButton { visible: foot.ap.untidy && !foot.ap.editing && !foot.detail; stamp: true; quiet: true; near: foot.near; text: "Tidy up"; onClicked: { foot.ap.tidy(); ApStage.sound("place") } }
        ApButton {
            visible: !foot.detail
            stamp: true
            quiet: !foot.ap.editing
            near: foot.near
            text: foot.ap.editing ? "Done" : "Arrange"
            onClicked: foot.ap.editing = !foot.ap.editing
        }
        ApButton {
            stamp: true
            quiet: true
            near: foot.near
            text: foot.detail ? "Back to the slide" : "Close"
            onClicked: { if (foot.detail) foot.back(); else foot.closeRequested() }
        }
    }
}
