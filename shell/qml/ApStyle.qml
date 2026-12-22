// The look of Aperture, GLaDOS's sheet (Aperture.qml), after the investment slides of Aperture
// Laboratories: a cool lavender-grey ground with a light behind the drawing, in a dark slate
// bezel, the drawing as the subject, and around it notes hung on it by thin leaders, set as the
// slides set theirs in three voices of one family: bold slanted for a title and the first words
// of a note, upright for what is read, slanted and small for the legal lines. Numbers stand in
// the sentences; only the clock keeps figures of its own. The one container on the slide is the
// rounded card of the slides' "FACT:" notes, for what GLaDOS says and what the stage builds;
// what is said while one points at the drawing stands on the dark glass of the captions
// (ApCaption). Orange is the machine that is down and nothing else; blue is what happens now;
// the cyan of the house is a dotted path in the drawing and the lamp on the bezel. The eye
// colours of the staff belong to their figures.
// Every measure is in units of the sheet (u: the height of the screen over 1080), so the sheet
// looks the same on every screen.
//
// The type is the condensed Univers Portal 2 sets everything in, where ApertureAssets/type.sh
// took it from Livio's own game into $XDG_DATA_HOME/strix/type (with the mark of the house
// beside it); on a machine without the game the sheet falls back to what StrixOS ships: Archivo
// at a narrow width, and the mark typeset.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    /// One unit in pixels; the sheet sets it from its height
    property real u: 1
    /// The colour of a mood, for a mark on a machine: orange for what needs you, blue otherwise
    function mood(m) {
        return m === "alert" || m === "bad" || m === "warn" ? orange : blue
    }
    function px(n) { return Math.round(n * u) }
    /// A text in which the name of a machine or an incident (DEG-CI-01, INC-4) is never broken
    /// at its hyphens: a word joiner, which draws nothing, follows each hyphen inside such a
    /// name, so a line breaks before the name instead
    function whole(s) { return String(s).replace(/\b([A-Z0-9]+)-(?=[A-Z0-9]+\b)/g, "$1-\u2060") }
    /// The first n letters of a text being written, with its names kept whole as in whole():
    /// a hyphen just written already holds on to the letter that will follow it
    function wholeTyped(s, n) {
        const t = String(s)
        return n >= t.length ? whole(t) : whole(t.slice(0, n + 1)).slice(0, -1)
    }
    /// A text that never ends in a line of one word: its last two words are held together, and
    /// its names are kept whole as in whole()
    function unwidowed(s) { return whole(held(s)) }
    function held(s) {
        const t = String(s)
        const at = t.lastIndexOf(" ")
        return at > 0 && t.length - at <= 14 ? t.slice(0, at) + "\u00a0" + t.slice(at + 1) : t
    }

    // ------------------------------------------------------------------ The menus
    /// Where the pictures lie that the game draws its own menus with (ui.sh of ApertureAssets),
    /// for the panel of a machine (ApPanel); `tiled` says whether they are there
    property string uiDir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/ui/"
    readonly property bool tiled: hasTiles.there
    function picture(name) { return "file://" + uiDir + name + ".png" }
    Probe { id: hasTiles; path: uiDir + "tile-c.png" }

    // ------------------------------------------------------------------ The type
    /// Where the faces and the mark taken from the game lie (type.sh of ApertureAssets)
    property string typeDir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/type/"
    // Each file is looked for quietly first: on a machine without the game nothing is asked
    // for that is not there, and nothing is said about it
    component Probe: FileView {
        property bool there: false
        printErrors: false
        onPathChanged: there = false
        onLoaded: there = true
        onLoadFailed: there = false
    }
    Probe { id: hasRegular; path: typeDir + "univers-cn.ttf" }
    Probe { id: hasHeavy; path: typeDir + "univers-bold-cn.ttf" }
    Probe { id: hasLight; path: typeDir + "univers-light-cn.ttf" }
    FontLoader { id: regular; source: hasRegular.there ? "file://" + typeDir + "univers-cn.ttf" : "" }
    FontLoader { id: heavy; source: hasHeavy.there ? "file://" + typeDir + "univers-bold-cn.ttf" : "" }
    FontLoader { id: light; source: hasLight.there ? "file://" + typeDir + "univers-light-cn.ttf" : "" }
    /// The faces of the game are there: one family in three weights, 47 Light, 57 and 67 Bold
    /// Condensed, told apart by weight
    readonly property bool univers: regular.status === FontLoader.Ready && heavy.status === FontLoader.Ready && light.status === FontLoader.Ready
    readonly property string sans: univers ? regular.name : "Archivo"
    readonly property string mono: "IBM Plex Mono"
    /// The mark of the house as one path and the box it is drawn in, or null (ApMark)
    property var mark: null
    FileView {
        path: typeDir + "aperture.svg"
        printErrors: false
        onPathChanged: ApStyle.mark = null
        onLoaded: {
            const box = text().match(/viewBox="0 0 ([\d.]+) ([\d.]+)"/), path = text().match(/ d="([^"]+)"/)
            ApStyle.mark = box && path ? { width: Number(box[1]), height: Number(box[2]), path: path[1] } : null
        }
        onLoadFailed: ApStyle.mark = null
    }
    /// The widths of Archivo (its axis `wdth`) where it stands in for the condensed Univers:
    /// what names something, what is read, and the tall figures
    readonly property real narrow: 74
    readonly property real plain: 84
    readonly property real tall: 62

    // ------------------------------------------------------------------ The colours
    /// The ink: a dark slate, never black; softer for what is read beside it
    readonly property color ink: "#1d1f27"
    readonly property color inkSoft: "#3a3d4a"
    readonly property color inkFaint: Qt.rgba(0.11, 0.12, 0.15, 0.55)
    /// A hairline rule, a leader, the line of a field: the same slate as the ink, a little lighter
    readonly property color rule: "#2a2c36"
    /// The fine line around a pale plate, and the one that outlines something to press
    readonly property color hair: Qt.rgba(0.11, 0.12, 0.16, 0.22)
    readonly property color edge: Qt.rgba(0.11, 0.12, 0.16, 0.42)
    /// The ground of the slide: cool lavender-grey, with a light behind the drawing that falls
    /// off to the corners, and the dark slate of its bezel, which the mark of the house shares
    readonly property color groundLight: "#d6d7e1"
    readonly property color groundMid: "#babec9"
    readonly property color groundEdge: "#a3a7bb"
    readonly property color slate: "#4a4c5c"
    /// The glass of the bezel, for what is said over the slide
    readonly property color slateGlass: Qt.rgba(0.2, 0.21, 0.26, 0.94)
    readonly property color pale: "#eef0f5"
    readonly property color paleSoft: Qt.rgba(0.93, 0.94, 0.96, 0.66)
    /// The card of the slides' "FACT:" notes: a pale, warm-white glass with a light inner edge
    readonly property color card: Qt.rgba(0.945, 0.945, 0.925, 0.72)
    readonly property color cardEdge: Qt.rgba(1, 1, 1, 0.6)
    readonly property color cardInk: "#1e1f24"
    readonly property real cardRound: Math.round(14 * u)
    /// What is stamped into the bezel, and the lamp beside it
    readonly property color stamp: "#a9acbd"
    readonly property color stampOff: "#7a7d8e"
    /// The pale plate of a chamber sign, and a tile of its row of pictograms
    readonly property color plate: "#eceef3"
    readonly property color paper: "#f6f7f9"
    readonly property color paperDeep: Qt.rgba(0, 0, 0, 0.07)
    /// Orange: it needs you. Blue: it is now
    readonly property color orange: "#e07a12"
    readonly property color orangeText: "#b4510a"
    readonly property color blue: "#2c9ad6"
    readonly property color blueText: "#0f5f91"
    /// The one colour of the house: the cyan of what fills a machine and of a dotted path in
    /// the drawing in three dimensions (ApScene3D, ApProp3D), and of the lamp on the bezel
    readonly property color theme: "#3cc4bd"
    readonly property color lamp: "#3fbf6f"
    /// Smoked glass and what stands on it, for the pointer of GLaDOS on the desktop (ApDart,
    /// GladosCursor)
    readonly property color smoke: "#0b0d10"
    readonly property color smokeTop: "#22262d"
    readonly property color glass: "#f5f7f9"
    readonly property color glassMuted: "#aab3bd"
    /// How a figure is let down by the hydraulics, as an easing curve: an even way, a little
    /// past the stop and back at nine tenths of the time, where the sound `lower` has its stop
    readonly property var lowering: [0.45, 0, 0.6, 1.25, 1, 1]
    /// Who speaks: the colour of the eye of a member of the staff, for their figures in three
    /// dimensions only
    readonly property var eyes: ({
        glados: "#ffb000", wheatley: "#3a9dff", anxiety: "#e9ecff", anger: "#ff3b2a", morality: "#b06cff",
        curiosity: "#ff9a1f", space: "#ffd21f", adventure: "#49d35a", turrets: "#ff2a2a", atlas: "#3a9dff", pbody: "#ff9a1f"
    })
    function eye(who) { return eyes[who] || theme }

    // ------------------------------------------------------------------ The lines
    /// The hairline: a rule of a sign, the outline of a plate
    readonly property real line: Math.max(1, Math.round(u))
    /// A leader, from the words of a note to what they are about: thin, as the slides draw it,
    /// and not rounded, so it keeps its weight on every screen
    readonly property real leader: Math.max(1, 1.5 * u)
    /// The dot a leader ends in, on what it points at
    readonly property real dot: Math.max(4, Math.round(6 * u))
    /// The pen of a drawing (a figure, a box) and its colour: fine and not black
    readonly property real pen: Math.max(1, Math.round(u))
    readonly property color draw: "#2b2f33"
    /// No corner on the sheet is round
    readonly property real round: 0
    readonly property real roundMd: 0
    readonly property real roundSm: 0

    function alpha(colour, opacity) { return Qt.rgba(colour.r, colour.g, colour.b, opacity) }
    function two(n) { return n < 10 ? "0" + n : "" + n }
}
