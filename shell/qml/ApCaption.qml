// What someone says on Aperture's slide, written while it is spoken: on smoked glass with a
// light line around it, who speaks in the colour of their eye, a meter that moves with the
// voice, and the line itself, letter by letter.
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
    readonly property real need: Math.max(ApStyle.px(92), whole.implicitHeight + ApStyle.px(40))
    implicitHeight: need

    Rectangle {
        id: plate
        width: parent.width
        height: Math.max(caption.need, caption.height)
        gradient: Gradient {
            GradientStop { position: 0; color: ApStyle.alpha(ApStyle.smokeTop, 0.95) }
            GradientStop { position: 1; color: ApStyle.alpha(ApStyle.smoke, 0.95) }
        }

        // Smoke: no outline, the colour of who speaks as a bar down the left side
        Rectangle { width: ApStyle.px(4); height: parent.height; color: caption.tint }

        Column {
            id: name
            x: ApStyle.px(30)
            anchors.verticalCenter: parent.verticalCenter
            width: ApStyle.px(178)
            spacing: ApStyle.px(8)
            ApText { width: parent.width; kind: "title"; size: 24; color: Qt.lighter(caption.tint, 1.25); text: caption.who }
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
                                color: 4 - index < bar.lit ? (bar.index < 12 ? ApStyle.glass : caption.tint) : ApStyle.alpha(ApStyle.glass, 0.12)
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
        Rectangle { x: name.x + name.width + ApStyle.px(12); y: ApStyle.px(18); width: ApStyle.line; height: parent.height - 2 * y; color: ApStyle.alpha(ApStyle.glass, 0.3) }

        // The whole line, never shown: it says how high the written one becomes
        ApText {
            id: whole
            visible: false
            width: line.width
            kind: "body"
            size: 22
            // Every line as high as the next, whatever face a sign in it is taken from
            lineHeightMode: Text.FixedHeight
            lineHeight: ApStyle.px(28)
            wrapMode: Text.Wrap
            maximumLineCount: 4
            text: ApStyle.whole(caption.text)
        }
        ApText {
            id: line
            x: name.x + name.width + ApStyle.px(30)
            // From where the whole line will begin: what stands does not move while the rest
            // is written
            y: Math.max(ApStyle.px(10), (parent.height - whole.implicitHeight) / 2)
            width: parent.width - x - ApStyle.px(26)
            kind: "body"
            size: 22
            color: ApStyle.glass
            lineHeightMode: Text.FixedHeight
            lineHeight: ApStyle.px(28)
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideNone
            // The caret stands after the last letter while it is written
            text: ApStyle.wholeTyped(caption.text, Math.floor(caption.typed)) + (caption.typed < caption.text.length ? "▌" : "")
        }
    }
}
