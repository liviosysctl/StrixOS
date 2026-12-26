// What every widget of the desktop is made on: the plate, the room it covers and what it knows
// about itself. The board sets cols, rows, arranging and live, the shelf sets preview, and from the
// cells it covers comes its shape, for which each widget lays itself out anew:
//   small (up to 2 by 2), wide (3 or more across), tall (up to 2 across, 3 or more high), large
// The options of a widget (Kinds) are properties of its root by the same name.
//   DeskWidget { id: widget; property bool seconds: false; Use { of: Load; when: widget.live } … }
import QtQuick
import Strix

Surface {
    id: root

    /// The cells it covers, also while it is being pulled
    property int cols: 4
    property int rows: 2
    readonly property string shape: cols < 3 ? (rows < 3 ? "small" : "tall") : (rows < 3 ? "wide" : "large")
    readonly property bool small: shape === "small"
    readonly property bool wide: shape === "wide"
    readonly property bool tall: shape === "tall"
    readonly property bool large: shape === "large"
    /// The desktop is being arranged: a drag moves it, nothing in it answers
    property bool arranging: false
    /// It stands in the shelf, to be looked at
    property bool preview: false
    /// Somebody can see it: no window fills the screen and the screen is not locked. Everything
    /// that reads or ticks does so only while this holds. Off until the board or the shelf has said
    /// what it is, so a preview in the making asks nobody
    property bool live: false
    // The dots of its plate come up around the pointer
    stage: live

    /// It is being written in: the board gets it the keys, and takes them back by setting it false
    property bool typing: false

    /// Room between the edge of the plate and what is on it; 0 lets a picture run to the edge
    property real padding: Theme.space4
    default property alias body: body.data

    /// A press on plain ground does something: `opened`; `opens` says what, in words
    property string opens: ""
    signal opened()
    /// An option was changed in the widget itself (the text of a note): the board keeps it
    signal kept(string key, var value)
    /// It asks for its options to be shown (a weather widget without a place)
    signal setup()

    implicitWidth: cols * (Theme.gridCell + Theme.space2) - Theme.space2
    implicitHeight: rows * (Theme.gridCell + Theme.space2) - Theme.space2
    readonly property bool answers: opens !== "" && !arranging && !preview
    tint: answers && over.hovered ? Theme.surfaceRaised : Theme.surface
    borderColor: arranging ? Theme.alpha(Theme.text, 0.3) : answers && over.hovered ? Theme.alpha(Theme.text, 0.28) : Theme.glassEdge
    Behavior on tint { ColorAnimation { duration: Theme.durFast } }
    Behavior on borderColor { ColorAnimation { duration: Theme.durFast } }

    Accessible.role: answers ? Accessible.Button : Accessible.Grouping
    Accessible.name: opens
    Accessible.onPressAction: if (answers) opened()

    HoverHandler { id: over; enabled: root.answers; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: root.answers; onTapped: root.opened() }

    Item {
        id: body
        x: root.padding
        y: root.padding
        width: parent.width - 2 * root.padding
        height: parent.height - 2 * root.padding
        enabled: !root.arranging && !root.preview
    }
}
