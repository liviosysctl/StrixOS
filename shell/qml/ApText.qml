// Text on the slide of Aperture, in one of its kinds (ApStyle), after the investment slides:
// bold and slanted where it names something, plain where it explains. One family and few
// sizes; nothing on the slide is smaller than `small`, and nothing is set in a mono face.
//   display  the title of the slide, heavy and slanted
//   lead     the first words of a note, heavy and slanted; the text runs on after them
//   title    a label on a leader, a name: bold and slanted
//   body     running text
//   small    what stands beside it: a note, a day
//   legal    the small slanted print under the title
//   caps     the name in light slanted capitals at the foot
//   code     a time, a key, the name of a machine: plain, with figures of one width
//   numeral  a large figure
import QtQuick

Text {
    id: root

    property string kind: "body"
    readonly property var kinds: ({
        display: { size: 58, weight: Font.ExtraBold, slant: true, tight: -0.6 },
        lead: { size: 36, weight: Font.ExtraBold, slant: true, tight: -0.3 },
        title: { size: 21, weight: Font.Bold, slant: true, tight: -0.2 },
        body: { size: 19, weight: Font.Normal, slant: false, tight: 0 },
        small: { size: 16, weight: Font.Normal, slant: false, tight: 0 },
        legal: { size: 15, weight: Font.Normal, slant: true, tight: 0 },
        caps: { size: 36, weight: Font.Light, slant: true, tight: 1 },
        code: { size: 16, weight: Font.Medium, slant: false, tight: 0 },
        numeral: { size: 58, weight: Font.ExtraBold, slant: true, tight: -0.6 }
    })
    readonly property var face: kinds[kind] || kinds.body
    /// Another size than the kind's, in units
    property real size: face.size

    color: ApStyle.ink
    font.family: ApStyle.sans
    font.letterSpacing: face.tight * ApStyle.u
    font.pixelSize: isFinite(size * ApStyle.u) ? Math.max(8, Math.round(size * ApStyle.u)) : 12
    font.weight: face.weight
    font.italic: face.slant
    font.features: ({ "tnum": 1 })
    elide: Text.ElideRight
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
}
