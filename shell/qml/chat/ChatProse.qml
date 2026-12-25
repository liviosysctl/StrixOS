// How the words are set that one comes to read and to write: the answers, what Livio said, the field.
// They are one step larger than the interface around them and stand further apart.
pragma Singleton
import QtQuick
import Quickshell
import Strix

Singleton {
    readonly property int size: letters.font.pixelSize
    readonly property int line: 22
    /// How far a line of it reaches
    function reach(text) { return letters.advanceWidth(text) }

    FontMetrics {
        id: letters
        font.family: Theme.sans
        // look: size because whole pages are read here, and the 13 of a label tires over a page
        font.pixelSize: 14
    }
}
