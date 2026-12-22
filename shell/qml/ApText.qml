// Text on the slide of Aperture, in one of its kinds, after the investment slides: one family,
// the condensed Univers of the game (ApStyle), in three voices the slides keep apart: 67 Bold
// Condensed, slanted, for the title and the first words of a note; 57 Condensed, upright, for
// what is read; and slanted 57 or 47 Light Condensed for the legal lines and the name at the
// foot. The game has no oblique faces: the slant is the one Qt gives an upright face. Sizes are
// few and those of the slides themselves, measured in the films of the game: a title at 47, what
// is read at 20 to 23, the first words of a note at 27, and only the legal print under that.
//   display  the title of the slide
//   lead     the first words of a note; the text runs on after them (ApNote)
//   title    a label on a leader, a name
//   body     running text
//   small    what stands beside it: a time, a day, the ones before
//   legal    the small slanted print under the title, and the keys of the slide
//   caps     the name at the foot, in light slanted capitals
//   code     the name of a machine, an address
//   numeral  the one figure that stands by itself, the time of day: light, below the title
//   label    the word over a part of a sign: light, spaced capitals
import QtQuick

Text {
    id: root

    property string kind: "body"
    readonly property var kinds: ({
        display: { size: 46, weight: Font.Bold, slant: true, tight: -0.2, width: ApStyle.narrow },
        lead: { size: 27, weight: Font.Bold, slant: true, tight: 0, width: ApStyle.narrow },
        title: { size: 17, weight: Font.Bold, slant: true, tight: 0.1, width: ApStyle.narrow },
        body: { size: 20, weight: Font.Normal, slant: false, tight: 0, width: ApStyle.plain },
        small: { size: 17, weight: Font.Normal, slant: false, tight: 0.1, width: ApStyle.plain },
        legal: { size: 15, weight: Font.Normal, slant: true, tight: 0.1, width: ApStyle.plain },
        caps: { size: 40, weight: Font.Light, slant: true, tight: 0.6, width: ApStyle.narrow },
        code: { size: 17, weight: Font.Normal, slant: false, tight: 0.2, width: ApStyle.plain },
        numeral: { size: 40, weight: Font.Light, slant: false, tight: -0.4, width: ApStyle.tall },
        label: { size: 13, weight: Font.Normal, slant: false, tight: 1.8, width: ApStyle.plain }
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
    font.capitalization: kind === "label" || kind === "caps" ? Font.AllUppercase : Font.MixedCase
    // Only the stand-in has a width to set; the condensed Univers is condensed already
    font.variableAxes: ApStyle.univers ? ({}) : ({ "wdth": face.width })
    font.features: ({ "tnum": 1 })
    // The faces of the game keep a wide gap between their lines (about one and a half of their
    // size); the slides set them closer, at about one and a quarter
    lineHeight: ApStyle.univers ? 0.85 : 1
    elide: Text.ElideRight
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
}
