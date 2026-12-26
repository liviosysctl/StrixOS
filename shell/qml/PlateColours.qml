// The two colours a picture brings to the desktop, as dots beside its name: its accent and the
// quieter second.
import QtQuick
import Strix

Row {
    id: root

    /// A plate as Theme.albums lists it
    property var plate: null

    spacing: Theme.space1
    Repeater {
        model: root.plate ? [root.plate.accent, root.plate.second].filter(colour => colour) : []
        Dot {
            required property color modelData
            width: Theme.space2
            height: Theme.space2
            color: modelData
        }
    }
}
