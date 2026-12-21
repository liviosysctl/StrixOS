// Text on the slide of Aperture, in one of its kinds (ApStyle), after the investment slides and
// the signs of the test chambers: one condensed grotesque, as Aperture sets its interface and
// its signs, bold and slanted where it names something, plain where it explains. One family
// and few sizes; nothing on the slide is smaller than `label`, and nothing is set in a mono
// face. The face is Archivo at a narrow width (ApStyle.narrow), which stands in for the
// condensed Univers of the game.
//   display  the title of the slide, heavy and slanted
//   lead     the first words of a note, heavy and slanted; the text runs on after them
//   title    a label on a leader, a name: bold and slanted
//   body     running text
//   small    what stands beside it: a note, a day
//   legal    the small slanted print under the title
//   caps     the name in light slanted capitals at the foot
//   code     a time, a key, the name of a machine: plain, with figures of one width
//   numeral  a large figure, tall and narrow as the number of a test chamber
//   label    the word over a part of a sign: small spaced capitals
import QtQuick

Text {
    id: root

    property string kind: "body"
    readonly property var kinds: ({
        display: { size: 60, weight: Font.ExtraBold, slant: true, tight: -0.4, width: ApStyle.narrow },
        lead: { size: 36, weight: Font.ExtraBold, slant: true, tight: -0.2, width: ApStyle.narrow },
        title: { size: 21, weight: Font.Bold, slant: true, tight: 0, width: ApStyle.narrow },
        body: { size: 19, weight: Font.Normal, slant: false, tight: 0, width: ApStyle.plain },
        small: { size: 16, weight: Font.Normal, slant: false, tight: 0.1, width: ApStyle.plain },
        legal: { size: 15, weight: Font.Normal, slant: true, tight: 0.1, width: ApStyle.plain },
        caps: { size: 36, weight: Font.Light, slant: true, tight: 1, width: ApStyle.narrow },
        code: { size: 16, weight: Font.DemiBold, slant: false, tight: 0.3, width: ApStyle.plain },
        numeral: { size: 76, weight: Font.DemiBold, slant: false, tight: -0.5, width: ApStyle.tall },
        label: { size: 13, weight: Font.DemiBold, slant: false, tight: 1.6, width: ApStyle.plain }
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
    font.capitalization: kind === "label" ? Font.AllUppercase : Font.MixedCase
    font.variableAxes: ({ "wdth": face.width })
    font.features: ({ "tnum": 1 })
    elide: Text.ElideRight
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
}
