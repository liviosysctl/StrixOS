// The QR code that pairs a phone (PhoneLink, packages/link), solid, in the colours of the text and the
// background of the theme. Its modules are the darker of the two in every theme and variant: a reader
// looks for dark modules on a light ground and does not find a code drawn the other way round.
// Settings › Phone and the welcome show it.
import QtQuick
import Strix

// look: plate because a reader of the code needs a light ground with a margin round it
Rectangle {
    id: sheet

    /// The rows of the code, "0" and "1" for each module
    property var rows: []
    /// The widest the code itself gets
    property int edge: 320

    readonly property int modules: rows.length
    readonly property real cell: modules > 0 ? Math.floor(sheet.edge / modules) : 0
    function brightness(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
    readonly property bool lightText: brightness(Theme.text) > brightness(Theme.background)
    readonly property color ink: lightText ? Theme.background : Theme.text

    width: modules * cell + 2 * Theme.space5
    height: width
    radius: Theme.radiusMd
    color: lightText ? Theme.text : Theme.background

    Grid {
        id: code
        x: Theme.space5
        y: Theme.space5
        columns: sheet.modules
        Repeater {
            model: sheet.rows.join("").split("")
            Rectangle {
                required property string modelData
                width: sheet.cell
                height: width
                color: modelData === "1" ? sheet.ink : "transparent"
            }
        }
    }
    Entrance {}
}
