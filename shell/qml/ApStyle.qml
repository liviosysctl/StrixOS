// The look of Aperture, GLaDOS's sheet (Aperture.qml): the wall of pale panels of the design
// system Aperture (import Aperture), and on it two kinds of plate only: Paper (pale, square, a
// fine line around it, the colour of who put it there as a bar down its left edge) for notes and
// cards, and Smoke (smoked glass, no outline, the eye colour of who speaks as a bar down its left
// edge) for what is said. Everything flat is square and casts no shadow; only GLaDOS's pointer
// floats. Every one of the staff is marked the same way: a dark disc with the lamp of its eye.
// Two colours mean something and are used sparingly: orange for what needs you, blue for what is
// now.
// Every measure is in units of the sheet (u: the height of the screen over 1080), so the sheet
// looks the same on every screen. The colours are those of the design system.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    /// One unit in pixels; the sheet sets it from its height
    property real u: 1
    /// The colour of a mood: of the lamp of who speaks, of a mark on a machine
    function mood(m) {
        return m === "alert" || m === "bad" ? "#ff5a2a" : m === "warn" ? "#f0a030" : m === "pleased" ? lamp : m === "curious" ? "#4a8dff" : theme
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

    /// A plate, and what lies a little deeper on it (under the pointer, a track)
    readonly property color paper: "#ffffff"
    readonly property color paperDeep: Qt.rgba(0, 0, 0, 0.07)
    readonly property color ink: "#101214"
    readonly property color inkSoft: Qt.rgba(0, 0, 0, 0.76)
    readonly property color inkFaint: Qt.rgba(0, 0, 0, 0.62)
    /// The fine line, and the one that outlines something to press
    readonly property color hair: Qt.rgba(0, 0, 0, 0.16)
    readonly property color edge: Qt.rgba(0, 0, 0, 0.38)
    /// The ground of the slide, a cool pale grey that grows lighter downward, its frame, and
    /// the one colour of the house: the cyan of a dotted path and of what fills a machine
    readonly property color slideTop: "#aab0bf"
    readonly property color slideFoot: "#dfe2e9"
    readonly property color frame: Qt.rgba(1, 1, 1, 0.62)
    readonly property color theme: "#3cc4bd"
    readonly property color orange: "#ff7a1a"
    readonly property color orangeSoft: "#ffe9d6"
    readonly property color orangeText: "#b04a00"
    readonly property color blue: "#0a6fe0"
    readonly property color blueSoft: "#dcebfc"
    readonly property color smoke: "#0b0d10"
    readonly property color smokeTop: "#22262d"
    readonly property color glass: "#f5f7f9"
    readonly property color glassMuted: "#aab3bd"

    /// The fine line of a rule or an edge
    readonly property real line: Math.max(1, Math.round(u))
    /// A leader, from the words of a note to what they are about, and the dot it ends in
    readonly property real leader: Math.max(2, Math.round(2.5 * u))
    readonly property real dot: Math.max(6, Math.round(8 * u))
    /// The one plate of the slide, where words stand over the drawing: pale, clear, outlined
    /// How a figure is let down by the hydraulics, as an easing curve: an even way, a little
    /// past the stop and back at nine tenths of the time, where the sound `lower` has its stop
    readonly property var lowering: [0.45, 0, 0.6, 1.25, 1, 1]
    readonly property color plate: Qt.rgba(0.93, 0.94, 0.96, 1)
    /// Who speaks: the colour of the eye of a member of the staff
    readonly property var eyes: ({
        glados: "#ffb000", wheatley: "#3a9dff", anxiety: "#e9ecff", anger: "#ff3b2a", morality: "#b06cff",
        curiosity: "#ff9a1f", space: "#ffd21f", adventure: "#49d35a", turrets: "#ff2a2a", atlas: "#3a9dff", pbody: "#ff9a1f"
    })
    function eye(who) { return eyes[who] || theme }
    /// The pen of a drawing (a figure, a box, a leader) and its colour: fine and not black
    readonly property real pen: Math.max(1, Math.round(u))
    readonly property color draw: "#2b2f33"
    /// The paper of a form on the desk
    readonly property color form: "#f6f1e4"
    readonly property color formLine: "#cfc6ae"
    readonly property color lamp: "#3fbf6f"
    /// The corners: a plate, what stands on it, a small box
    readonly property real round: px(12)
    readonly property real roundMd: px(8)
    readonly property real roundSm: px(4)

    readonly property string sans: "Archivo"
    readonly property string mono: "IBM Plex Mono"
    /// The widths of Archivo (its axis `wdth`, 62 to 125), for the condensed grotesque Aperture
    /// sets its interface and its signs in: what names something, what is read, and the tall
    /// figures of a chamber number
    readonly property real narrow: 80
    readonly property real plain: 90
    readonly property real tall: 62

    function alpha(colour, opacity) { return Qt.rgba(colour.r, colour.g, colour.b, opacity) }
    function two(n) { return n < 10 ? "0" + n : "" + n }
}
