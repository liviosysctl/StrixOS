// What someone says on Aperture's slide, written while it is spoken: on the slate glass of the
// slide's bezel, who speaks in the bold slanted face, a meter of lamp cells that moves with the
// voice, and the line itself, letter by letter. The colour of who speaks is their figure's eye,
// and stays there: `tint` is kept for callers and draws nothing.
//   ApCaption { who: "GLaDOS"; tint: "#ffb000"; text: "…"; typed: 12; speaking: true }
import QtQuick

Item {
    id: caption

    property string who: ""
    property color tint: ApStyle.theme
    property string text: ""
    /// How many letters stand already
    property real typed: text.length
    property bool speaking: false

    /// The height its line wants once it is written whole, so the plate does not grow while it
    /// is typed; the plate takes the height it is given (whole rows of the slide's grid), never
    /// less than that
    readonly property real need: Math.max(ApStyle.px(84), whole.implicitHeight + ApStyle.px(36))
    implicitHeight: need

    Rectangle {
        id: plate
        width: parent.width
        height: Math.max(caption.need, caption.height)
        color: ApStyle.slateGlass

        Column {
            id: name
            x: ApStyle.px(24)
            anchors.verticalCenter: parent.verticalCenter
            width: ApStyle.px(150)
            spacing: ApStyle.px(8)
            ApText { width: parent.width; kind: "lead"; size: 20; color: ApStyle.pale; text: caption.who }
            // The meter: it moves while the voice is heard. Its columns are cells of lamps, as
            // the clocks and indicator boards of the test chambers are made: the unlit cells
            // stay faintly there
            Row {
                spacing: ApStyle.px(2)
                height: ApStyle.px(18)
                Repeater {
                    model: 16
                    Column {
                        id: bar
                        required property int index
                        property real level: 0.15
                        readonly property int lit: Math.max(1, Math.round(level * 5))
                        anchors.bottom: parent.bottom
                        spacing: Math.max(1, Math.round(ApStyle.u))
                        Repeater {
                            model: 5
                            Rectangle {
                                required property int index
                                width: ApStyle.px(4)
                                height: Math.max(2, Math.round(3 * ApStyle.u))
                                color: 4 - index < bar.lit ? ApStyle.pale : ApStyle.alpha(ApStyle.pale, 0.12)
                            }
                        }
                        Timer {
                            interval: 95 + bar.index * 3
                            running: caption.visible
                            repeat: true
                            onTriggered: bar.level = caption.speaking ? 0.2 + Math.random() * 0.8 * (1 - bar.index / 26) : 0.12
                        }
                    }
                }
            }
        }
        Rectangle { x: name.x + name.width + ApStyle.px(12); y: ApStyle.px(18); width: ApStyle.line; height: parent.height - 2 * y; color: ApStyle.alpha(ApStyle.pale, 0.25) }

        // The whole line, never shown: it says how high the written one becomes
        ApText {
            id: whole
            visible: false
            width: line.width
            kind: "body"
            size: 19
            // Every line as high as the next, whatever face a sign in it is taken from
            lineHeightMode: Text.FixedHeight
            lineHeight: ApStyle.px(24)
            wrapMode: Text.Wrap
            maximumLineCount: 4
            text: ApStyle.unwidowed(caption.text)
        }
        ApText {
            id: line
            x: name.x + name.width + ApStyle.px(26)
            // From where the whole line will begin: what stands does not move while the rest
            // is written
            y: Math.max(ApStyle.px(10), (parent.height - whole.implicitHeight) / 2)
            width: parent.width - x - ApStyle.px(26)
            kind: "body"
            size: 19
            color: ApStyle.pale
            lineHeightMode: Text.FixedHeight
            lineHeight: ApStyle.px(24)
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideNone
            // The caret stands after the last letter while it is written
            text: ApStyle.wholeTyped(ApStyle.held(caption.text), Math.floor(caption.typed)) + (caption.typed < caption.text.length ? "▌" : "")
        }
    }
}
